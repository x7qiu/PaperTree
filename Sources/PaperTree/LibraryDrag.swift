import AppKit
import PaperTreeCore
import SwiftUI

enum LibraryDragRow {
  case tagRoot
  case tag(String)
  case paper(UUID)
  case collection(UUID)
  case collectionRoot

  var rootTarget: Self? {
    switch self {
    case .tag: .tagRoot
    case .collection: .collectionRoot
    default: nil
    }
  }
}

/// Identify a native row by its actual model, including after sorting/scrolling.
/// This marker is transparent to normal selection, double clicks and menus.
struct LibraryRowMarker: NSViewRepresentable {
  let row: LibraryDragRow
  init(_ row: LibraryDragRow) { self.row = row }

  final class Marker: NSView {
    var row: LibraryDragRow?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }
  func makeNSView(context: Context) -> Marker { Marker() }
  func updateNSView(_ view: Marker, context: Context) { view.row = row }
}

/// A single local gesture spans the split view. Defer native selection only
/// until AppKit distinguishes a click from a drag. No pasteboard data leaves
/// the app, and the normal PDF drop target continues to handle file imports.
struct LibraryDrag: NSViewRepresentable {
  let store: Store
  let dropZone: SidebarDropZone
  @Environment(\.undoManager) private var undoManager
  func makeNSView(context: Context) -> Handler { Handler() }
  func updateNSView(_ view: Handler, context: Context) {
    view.store = store
    view.dropZone = dropZone
    view.actions = undoManager
  }

  final class RowPan: NSPanGestureRecognizer {
    override func canBePrevented(by preventingGestureRecognizer: NSGestureRecognizer) -> Bool {
      false
    }
  }

  @MainActor final class Handler: NSView, NSGestureRecognizerDelegate {
    weak var store: Store?
    weak var dropZone: SidebarDropZone?
    weak var actions: UndoManager?
    private var source: LibraryDragRow?
    private var selection = Set<UUID>()
    private weak var library: Library?
    private let overlay = Feedback()
    private var sidebarPreview: SidebarPreviewPanel?
    private var eventMonitor: Any?
    private var wheelUntil: TimeInterval = 0
    private var edgeTimer: Timer?
    private weak var originTable: NSTableView?
    private lazy var pan: NSPanGestureRecognizer = {
      let gesture = RowPan(target: self, action: #selector(track(_:)))
      gesture.delaysPrimaryMouseButtonEvents = true
      gesture.delegate = self
      return gesture
    }()

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      pan.view?.removeGestureRecognizer(pan)
      finish()
      guard window != nil else { return }
      DispatchQueue.main.async { [weak self] in
        guard let self, let root = self.window?.contentView, self.pan.view == nil else { return }
        root.addGestureRecognizer(self.pan)
      }
    }

    private func marker(in view: NSView) -> LibraryDragRow? {
      if let marker = view as? LibraryRowMarker.Marker { return marker.row }
      for child in view.subviews {
        if let row = marker(in: child) { return row }
      }
      return nil
    }

    private func table(at point: NSPoint) -> NSTableView? {
      guard let root = pan.view else { return nil }
      var view = root.hitTest(root.superview?.convert(point, from: nil) ?? point)
      while let current = view {
        if let table = current as? NSTableView { return table }
        view = current.superview
      }
      return nil
    }

    private func hit(_ point: NSPoint) -> (row: LibraryDragRow, table: NSTableView, bounds: NSRect)? {
      guard let table = table(at: point) else { return nil }
      let index = table.row(at: table.convert(point, from: nil))
      guard index >= 0, let rowView = table.rowView(atRow: index, makeIfNecessary: false),
        let row = marker(in: rowView)
      else { return nil }
      // A partly visible row can extend behind the footer. Keep its drop
      // indicator inside the exposed part of the list.
      let rect = table.convert(table.rect(ofRow: index), to: nil).intersection(viewport(table))
      guard rect.contains(point) else { return nil }
      return (row, table, rect)
    }

    // The sidebar scrolls behind the macOS title bar and the settings footer.
    // Use the unobstructed area, in window coordinates (positive Y is up).
    private func viewport(_ table: NSTableView) -> NSRect {
      guard let window, let clip = table.enclosingScrollView?.contentView else { return .zero }
      var rect = clip.convert(clip.bounds, to: nil).intersection(window.contentLayoutRect)
      if let footer = dropZone?.boundsInWindow, footer.midX >= rect.minX, footer.midX <= rect.maxX {
        let bottom = max(rect.minY, footer.maxY)
        rect = NSRect(
          x: rect.minX, y: bottom, width: rect.width, height: max(0, rect.maxY - bottom))
      }
      return rect
    }

    private func scrollTable(at point: NSPoint) -> NSTableView? {
      // The source row may have scrolled out of the list. The table and
      // captured ID stay valid even if AppKit recycles that row's view.
      if source?.rootTarget != nil, let sidebar = originTable {
        let rect = viewport(sidebar)
        if point.x >= rect.minX && point.x <= rect.maxX {
          return rect.insetBy(dx: 0, dy: -5).contains(point) ? sidebar : nil
        }
      }
      if case .collection = source { return nil }
      guard let table = table(at: point), table !== originTable else { return nil }
      return table
    }

    private func scroll(_ table: NSTableView, by delta: CGFloat) {
      guard delta != 0, let scroll = table.enclosingScrollView else { return }
      let clip = scroll.contentView
      let proposed = clip.bounds.offsetBy(dx: 0, dy: clip.isFlipped ? delta : -delta)
      let next = clip.constrainBoundsRect(proposed).origin
      guard next != clip.bounds.origin else { return }
      clip.scroll(to: next)
      scroll.reflectScrolledClipView(clip)
      table.layoutSubtreeIfNeeded()
      // A stationary pointer can now be over a different row.
      track(pan)
    }

    private func scrollWheelDuringDrag(_ event: NSEvent) -> Bool {
      guard event.scrollingDeltaY != 0,
        let table = scrollTable(at: pan.location(in: nil))
      else { return false }
      if source?.rootTarget != nil, table !== originTable { return false }
      wheelUntil = ProcessInfo.processInfo.systemUptime + 0.4
      let distance = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 24)
      scroll(table, by: -distance)
      return true
    }

    private func scrollAtEdge() {
      guard ProcessInfo.processInfo.systemUptime >= wheelUntil else { return }
      let point = pan.location(in: nil)
      guard let table = scrollTable(at: point), rootTarget(at: point) == nil else { return }
      let rect = viewport(table)
      guard rect.height > 0 else { return }
      let edge = min(48, rect.height / 4)
      let top = rect.maxY - point.y
      let bottom = point.y - rect.minY
      let distance = min(top, bottom)
      guard distance < edge else { return }
      let speed = 2 + 14 * (1 - max(0, distance) / edge)
      scroll(table, by: top < bottom ? -speed : speed)
    }

    private func rootTarget(at point: NSPoint) -> (
      row: LibraryDragRow, table: NSTableView, bounds: NSRect
    )? {
      guard let target = source?.rootTarget, let zone = dropZone, zone.active,
        let footer = zone.boundsInWindow, let sidebar = originTable
      else { return nil }
      let rect = viewport(sidebar)
      let leftEdge = rect.contains(point) && point.x < rect.minX + 26
      guard footer.contains(point) || leftEdge else { return nil }
      return (target, sidebar, footer)
    }

    func gestureRecognizer(
      _ gestureRecognizer: NSGestureRecognizer,
      shouldAttemptToRecognizeWith event: NSEvent
    ) -> Bool {
      guard event.type == .leftMouseDown else { return true }
      source = nil
      guard event.clickCount == 1,
        event.modifierFlags.intersection([.shift, .control, .command, .option]).isEmpty,
        let store, store.panel == nil, !store.transferring,
        let start = hit(event.locationInWindow)
      else { return false }
      if case .tagRoot = start.row { return false }
      if case .collectionRoot = start.row { return false }
      if case .paper = start.row, store.source == .trash { return false }
      source = start.row
      originTable = start.table
      selection = store.selection
      library = store.library
      return true
    }

    // Without this ordering, the native table can start its own selection
    // drag and suppress the pan before it reaches the opposite list.
    func gestureRecognizer(
      _ gestureRecognizer: NSGestureRecognizer,
      shouldBeRequiredToFailBy otherGestureRecognizer: NSGestureRecognizer
    ) -> Bool {
      true
    }
    func gestureRecognizerShouldBegin(_ gestureRecognizer: NSGestureRecognizer) -> Bool {
      return source != nil
    }

    private func assignment(to destination: LibraryDragRow) -> PaperDrop? {
      guard let store, store.source != .trash else { return nil }
      switch (source, destination) {
      case (.tag(let name), .paper(let id)), (.paper(let id), .tag(let name)):
        return PaperDrop(.tag(name), row: id, selection: selection)
      case (.paper(let id), .collection(let folder)):
        guard store.catalog.manualCollection(folder) != nil else { return nil }
        return PaperDrop(.collection(folder), row: id, selection: selection)
      default: return nil
      }
    }

    @objc private func track(_ gesture: NSPanGestureRecognizer) {
      guard let root = gesture.view, let store, let source, let library,
        store.library === library, store.panel == nil, !store.transferring
      else {
        finish()
        return
      }
      switch gesture.state {
      case .began where overlay.superview == nil:
        if let window {
          switch source {
          case .tag(let tag):
            dropZone?.active = store.catalog.parentTag(of: tag) != nil
            sidebarPreview = SidebarPreviewPanel(name: tag, color: store.color(tag), parent: window)
          case .collection(let id):
            guard let folder = store.catalog.manualCollection(id) else { finish(); return }
            dropZone?.active = folder.parent != nil
            sidebarPreview = SidebarPreviewPanel(
              name: folder.name, color: .pine, isCollection: true, parent: window)
          default: break
          }
        }
        overlay.frame = root.bounds
        overlay.autoresizingMask = [.width, .height]
        root.addSubview(overlay, positioned: .above, relativeTo: nil)
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] timer in
          MainActor.assumeIsolated {
            guard let self else {
              timer.invalidate()
              return
            }
            self.scrollAtEdge()
          }
        }
        edgeTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel]) {
          [weak self] event in
          guard let self, event.window === self.window else { return event }
          if event.type == .scrollWheel {
            return self.scrollWheelDuringDrag(event) ? nil : event
          }
          guard event.keyCode == 53 else { return event }
          self.pan.isEnabled = false
          self.pan.isEnabled = true
          self.finish()
          return nil
        }
        fallthrough
      case .began, .changed, .ended:
        let point = gesture.location(in: nil)
        let target = rootTarget(at: point) ?? hit(point)
        if let target {
          switch (source, target.row) {
          case (.tag(let name), .tag), (.tag(let name), .tagRoot):
            let parent: String? = if case .tag(let tag) = target.row { tag } else { nil }
            handleMove(
              valid: store.catalog.canMoveTag(name, under: parent),
              tint: store.color(parent ?? name), bounds: target.bounds, table: target.table,
              gesture: gesture
            ) { store.moveTag(name, under: parent, undoManager: $0) }
            return
          case (.collection(let id), .collection), (.collection(let id), .collectionRoot):
            let parent: UUID? = if case .collection(let folder) = target.row { folder } else { nil }
            handleMove(
              valid: store.catalog.canMoveCollection(id, under: parent),
              tint: .pine, bounds: target.bounds, table: target.table, gesture: gesture
            ) { store.moveCollection(id, under: parent, undoManager: $0) }
            return
          default: break
          }
        }
        let drop = target.flatMap { assignment(to: $0.row) }
        if gesture.state == .ended {
          let paperTable = if case .paper = source { originTable } else { target?.table }
          finish()
          if let drop, !drop.affectedIDs(in: store.papers).isEmpty {
            if case .tag(let tag) = drop.target, !store.tags.contains(tag) { return }
            // The search field has its own undo manager. Return keyboard
            // focus to the library without changing the search or selection.
            if window?.firstResponder is NSTextView {
              window?.makeFirstResponder(paperTable)
            }
            store.applyPaperDrop(drop, undoManager: actions ?? window?.undoManager)
          }
          return
        }
        overlay.location = gesture.location(in: overlay)
        var count = 0
        var hint: String?
        if let drop, let target {
          count = drop.affectedIDs(in: store.papers).count
          overlay.destination = .assignment(overlay.convert(target.bounds, from: nil))
          let name: String
          let duplicate: String
          switch drop.target {
          case .tag(let tag):
            name = tag
            duplicate = "Already tagged"
            overlay.tint = NSColor(store.color(tag))
          case .collection(let id):
            name = store.catalog.manualCollection(id)?.name ?? "Collection"
            duplicate = "Already in collection"
            overlay.tint = NSColor(Color.pine)
          }
          if sidebarPreview != nil {
            hint =
              count == 0 ? duplicate : count == 1 ? "Add to paper" : "Add to \(count) papers"
          } else {
            overlay.label =
              count == 0
              ? duplicate : "+  \(name)" + (count > 1 ? "  ·  \(count) papers" : "")
          }
        } else {
          overlay.destination = nil
          switch source {
          case .tagRoot, .collectionRoot: return
          case .tag, .collection:
            break
          case .paper(let id):
            overlay.label =
              selection.contains(id) && selection.count > 1
              ? "\(selection.count) papers" : store.papers[id]?.title ?? "Paper"
            overlay.tint = NSColor(Color.pine)
          }
        }
        if let sidebarPreview {
          overlay.label = ""
          sidebarPreview.follow(gesture.location(in: nil), hint: hint)
        }
        overlay.needsDisplay = true
        (count > 0 ? NSCursor.dragCopy : NSCursor.operationNotAllowed).set()
      default: finish()
      }
    }

    private func handleMove(
      valid: Bool, tint: Color, bounds: NSRect, table: NSTableView,
      gesture: NSPanGestureRecognizer, move: (UndoManager?) -> Void
    ) {
      if gesture.state == .ended {
        finish()
        guard valid else { return }
        if window?.firstResponder is NSTextView { window?.makeFirstResponder(table) }
        move(actions ?? window?.undoManager)
        return
      }
      overlay.destination = valid ? .parent(overlay.convert(bounds, from: nil)) : nil
      overlay.tint = NSColor(tint)
      overlay.label = ""
      // Keep the translucent preview below the bar, even near the top of the row.
      var point = gesture.location(in: nil)
      if valid && bounds.contains(point) { point.y = min(point.y, bounds.minY + 6) }
      sidebarPreview?.follow(point, hint: nil)
      overlay.needsDisplay = true
      (valid ? NSCursor.closedHand : NSCursor.operationNotAllowed).set()
    }

    private func finish() {
      sidebarPreview?.dismiss()
      sidebarPreview = nil
      edgeTimer?.invalidate()
      edgeTimer = nil
      originTable = nil
      if let eventMonitor {
        NSEvent.removeMonitor(eventMonitor)
        self.eventMonitor = nil
      }
      wheelUntil = 0
      if dropZone?.active == true { dropZone?.active = false }
      if overlay.superview != nil {
        overlay.removeFromSuperview()
        NSCursor.arrow.set()
      }
      source = nil
      selection = []
      library = nil
    }
  }

  final class Feedback: NSView {
    var tint = NSColor.systemGreen
    var location = NSPoint.zero
    enum Destination {
      case assignment(NSRect)
      case parent(NSRect)
    }
    var destination: Destination?
    var label = ""
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
      switch destination {
      case .parent(let row) where row.width > 20 && row.height >= 4:
        // This AppKit overlay is unflipped, so minY is the lower edge.
        let bar = NSRect(x: row.minX + 9, y: row.minY + 1, width: row.width - 18, height: 3)
        tint.withAlphaComponent(0.13).setFill()
        NSBezierPath(roundedRect: row.insetBy(dx: 5, dy: 1), xRadius: 6, yRadius: 6).fill()
        tint.setFill()
        NSBezierPath(roundedRect: bar, xRadius: 1.5, yRadius: 1.5).fill()
      case .assignment(let row) where row.height > 3:
        let path = NSBezierPath(
          roundedRect: row.insetBy(dx: 4, dy: 1), xRadius: 7, yRadius: 7)
        tint.withAlphaComponent(0.15).setFill()
        path.fill()
        tint.setStroke()
        path.lineWidth = 2
        path.stroke()
      default: break
      }
      guard !label.isEmpty else { return }
      let style = NSMutableParagraphStyle()
      style.lineBreakMode = .byTruncatingTail
      let text = NSAttributedString(
        string: label,
        attributes: [
          .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
          .foregroundColor: NSColor.labelColor, .paragraphStyle: style,
        ])
      let width = min(260, ceil(text.size().width) + 40)
      let rect = CGRect(
        x: max(4, min(bounds.width - width - 4, location.x + 16)),
        y: max(4, min(bounds.height - 34, location.y - 39)), width: width, height: 30)
      let badge = NSBezierPath(roundedRect: rect, xRadius: 15, yRadius: 15)
      NSColor.windowBackgroundColor.setFill()
      badge.fill()
      tint.setStroke()
      badge.lineWidth = 1.5
      badge.stroke()
      tint.setFill()
      NSBezierPath(ovalIn: CGRect(x: rect.minX + 11, y: rect.midY - 5, width: 10, height: 10))
        .fill()
      text.draw(in: CGRect(x: rect.minX + 27, y: rect.midY - 8, width: width - 36, height: 17))
    }
  }
}

/// A translucent copy of the sidebar label. Its identity stays constant when
/// the prospective destination (and therefore the action hint) changes.
struct SidebarDragPreview: View {
  let name: String
  let color: Color
  var hint: String?
  var isCollection = false
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      if isCollection {
        Image(systemName: "folder").foregroundStyle(color)
      } else {
        Circle().fill(color).frame(width: 10, height: 10)
          .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: name).font(.system(size: 14, weight: .medium)).foregroundStyle(
          Color.forestInk)
        if let hint {
          Text(verbatim: hint).font(.caption).foregroundStyle(Color.mutedInk)
        }
      }.lineLimit(1).truncationMode(.middle)
    }
    .padding(.horizontal, 12).padding(.vertical, 8)
    .frame(maxWidth: 280, alignment: .leading)
    .fixedSize()
    .background {
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .fill(Color.paperField)
        .overlay {
          RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color.opacity(0.11))
        }
        .overlay {
          RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(color.opacity(0.36))
        }
    }
    .compositingGroup()
    .opacity(reduceTransparency ? 1 : 0.83)
    .shadow(color: .black.opacity(0.22), radius: 5, y: 3)
    .padding(10)
    .accessibilityHidden(true)
  }
}

/// A nonactivating child window stays above the sidebar and inspector even
/// when the pointer crosses between their separate AppKit hosting views.
@MainActor private final class SidebarPreviewPanel {
  private let panel: NSPanel
  private let host: NSHostingView<SidebarDragPreview>
  private weak var parent: NSWindow?

  init(name: String, color: Color, isCollection: Bool = false, parent: NSWindow) {
    self.parent = parent
    host = NSHostingView(
      rootView: SidebarDragPreview(name: name, color: color, isCollection: isCollection))
    panel = NSPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    panel.animationBehavior = .none
    panel.appearance = parent.effectiveAppearance
    panel.contentView = host
    panel.setContentSize(host.fittingSize)
  }

  func follow(_ location: NSPoint, hint: String?) {
    guard let parent else { return }
    if host.rootView.hint != hint {
      host.rootView.hint = hint
      panel.setContentSize(host.fittingSize)
    }
    let point = parent.convertPoint(toScreen: location)
    let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? parent.screen
    let area = screen?.visibleFrame ?? parent.frame
    let size = panel.frame.size
    var x = point.x + 6
    var y = point.y - size.height - 5
    if x + size.width > area.maxX { x = point.x - size.width - 6 }
    if y < area.minY { y = point.y + 5 }
    panel.setFrameOrigin(NSPoint(x: x, y: y))
    if panel.parent == nil {
      parent.addChildWindow(panel, ordered: .above)
      panel.orderFront(nil)
    }
  }

  func dismiss() {
    parent?.removeChildWindow(panel)
    panel.orderOut(nil)
  }
}
