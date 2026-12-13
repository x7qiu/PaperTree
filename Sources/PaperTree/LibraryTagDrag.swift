import AppKit
import PaperTreeCore
import SwiftUI

enum TagDragRow {
  case tag(String)
  case paper(UUID)
}

/// Identify a native row by its actual model, including after sorting/scrolling.
/// This marker is transparent to normal selection, double clicks and menus.
struct TagRowMarker: NSViewRepresentable {
  let row: TagDragRow
  init(_ row: TagDragRow) { self.row = row }

  final class Marker: NSView {
    var row: TagDragRow?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }
  func makeNSView(context: Context) -> Marker { Marker() }
  func updateNSView(_ view: Marker, context: Context) { view.row = row }
}

/// A single local gesture spans the split view. Defer native selection only
/// until AppKit distinguishes a click from a drag. No pasteboard data leaves
/// the app, and the normal PDF drop target continues to handle file imports.
struct LibraryTagDrag: NSViewRepresentable {
  let store: Store
  @Environment(\.undoManager) private var undoManager
  func makeNSView(context: Context) -> Handler { Handler() }
  func updateNSView(_ view: Handler, context: Context) {
    view.store = store
    view.actions = undoManager
  }

  final class RowPan: NSPanGestureRecognizer {
    override func canBePrevented(by preventingGestureRecognizer: NSGestureRecognizer) -> Bool {
      false
    }
  }

  @MainActor final class Handler: NSView, NSGestureRecognizerDelegate {
    weak var store: Store?
    weak var actions: UndoManager?
    private var source: TagDragRow?
    private var selection = Set<UUID>()
    private weak var library: Library?
    private let overlay = Feedback()
    private var escape: Any?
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

    private func marker(in view: NSView) -> TagDragRow? {
      if let marker = view as? TagRowMarker.Marker { return marker.row }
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

    private func hit(_ point: NSPoint) -> (row: TagDragRow, table: NSTableView, bounds: NSRect)? {
      guard let table = table(at: point) else { return nil }
      let index = table.row(at: table.convert(point, from: nil))
      guard index >= 0, let rowView = table.rowView(atRow: index, makeIfNecessary: false),
        let row = marker(in: rowView)
      else { return nil }
      let rect = table.rect(ofRow: index).intersection(table.visibleRect)
      return (row, table, table.convert(rect, to: nil))
    }

    // Scroll the destination list while the pointer rests near either edge.
    private func scrollAtEdge() {
      let point = pan.location(in: nil)
      guard let table = table(at: point), table !== originTable else { return }
      let visible = table.visibleRect
      let y = table.convert(point, from: nil).y
      let delta: CGFloat = y < visible.minY + 20 ? -12 : y > visible.maxY - 20 ? 12 : 0
      guard delta != 0 else { return }
      let next = max(0, min(table.bounds.height - visible.height, visible.minY + delta))
      guard abs(next - visible.minY) > 0.5 else { return }
      table.scroll(NSPoint(x: visible.minX, y: next))
      track(pan)
    }

    func gestureRecognizer(
      _ gestureRecognizer: NSGestureRecognizer,
      shouldAttemptToRecognizeWith event: NSEvent
    ) -> Bool {
      guard event.type == .leftMouseDown else { return true }
      source = nil
      guard event.clickCount == 1,
        event.modifierFlags.intersection([.shift, .control, .command, .option]).isEmpty,
        let store, store.panel == nil, store.source != .trash,
        let start = hit(event.locationInWindow)
      else { return false }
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

    private func assignment(to destination: TagDragRow) -> TagDrop? {
      switch (source, destination) {
      case (.tag(let name), .paper(let id)), (.paper(let id), .tag(let name)):
        return TagDrop(tag: name, row: id, selection: selection)
      default: return nil
      }
    }

    @objc private func track(_ gesture: NSPanGestureRecognizer) {
      guard let root = gesture.view, let store, let source, let library,
        store.library === library, store.panel == nil
      else {
        finish()
        return
      }
      switch gesture.state {
      case .began where overlay.superview == nil:
        overlay.frame = root.bounds
        overlay.autoresizingMask = [.width, .height]
        root.addSubview(overlay, positioned: .above, relativeTo: nil)
        let timer = Timer(timeInterval: 0.09, repeats: true) { [weak self] timer in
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
        escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
          guard event.keyCode == 53, let self, event.window === self.window else { return event }
          self.pan.isEnabled = false
          self.pan.isEnabled = true
          self.finish()
          return nil
        }
        fallthrough
      case .began, .changed, .ended:
        let target = hit(gesture.location(in: nil))
        let drop = target.flatMap { assignment(to: $0.row) }
        if gesture.state == .ended {
          let paperTable = if case .paper = source { originTable } else { target?.table }
          finish()
          if let drop, store.tags.contains(drop.tag), !drop.changes(in: store.papers).isEmpty {
            // The search field has its own undo manager. Return keyboard
            // focus to the library without changing the search or selection.
            if window?.firstResponder is NSTextView {
              window?.makeFirstResponder(paperTable)
            }
            store.applyTagDrop(drop, undoManager: actions ?? window?.undoManager)
          }
          return
        }
        overlay.location = gesture.location(in: overlay)
        var count = 0
        if let drop, let target {
          let key = drop.tag.canonical
          count = drop.ids.reduce(0) { total, id in
            guard let paper = store.papers[id], !paper.trashed,
              !paper.tags.contains(where: { $0.canonical == key })
            else { return total }
            return total + 1
          }
          overlay.destination = overlay.convert(target.bounds, from: nil)
          overlay.tint = NSColor(store.color(drop.tag))
          overlay.label =
            count == 0
            ? "Already tagged" : "+  \(drop.tag)" + (count > 1 ? "  ·  \(count) papers" : "")
        } else {
          overlay.destination = nil
          switch source {
          case .tag(let tag):
            overlay.label = tag
            overlay.tint = NSColor(store.color(tag))
          case .paper(let id):
            overlay.label =
              selection.contains(id) && selection.count > 1
              ? "\(selection.count) papers" : store.papers[id]?.title ?? "Paper"
            overlay.tint = NSColor(Color.pine)
          }
        }
        overlay.needsDisplay = true
        (count > 0 ? NSCursor.dragCopy : NSCursor.operationNotAllowed).set()
      default: finish()
      }
    }

    private func finish() {
      edgeTimer?.invalidate()
      edgeTimer = nil
      originTable = nil
      if let escape {
        NSEvent.removeMonitor(escape)
        self.escape = nil
      }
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
    var destination: NSRect?
    var label = ""
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
      if let destination, destination.height > 3 {
        let path = NSBezierPath(
          roundedRect: destination.insetBy(dx: 4, dy: 1), xRadius: 7, yRadius: 7)
        tint.withAlphaComponent(0.15).setFill()
        path.fill()
        tint.setStroke()
        path.lineWidth = 2
        path.stroke()
      }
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
