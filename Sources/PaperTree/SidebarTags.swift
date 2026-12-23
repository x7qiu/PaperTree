import PaperTreeCore
import SwiftUI

/// One list row per tag. Nested DisclosureGroups could reuse a stale
/// hosting view when a drag moved a branch across outline levels.
struct SidebarTags: View {
  @EnvironmentObject private var s: Store
  @ViewState private var collapsed = Set<String>()

  var body: some View {
    let rows = s.catalog.visibleTagRows(s.tags, collapsed: collapsed)
    ForEach(rows) { row in
      HStack(spacing: 6) {
        if row.hasChildren {
          SidebarDisclosure(name: row.name, collapsed: collapsed.contains(row.id)) {
            if !collapsed.insert(row.id).inserted { collapsed.remove(row.id) }
          }.frame(width: 16, height: 22)
        } else {
          Color.clear.frame(width: 16, height: 22)
        }
        Circle().fill(s.color(row.name)).frame(width: 9, height: 9)
        Text(verbatim: row.name).lineLimit(1).truncationMode(.tail)
        Spacer(minLength: 3)
        SidebarCount(count: s.overview.tagMembers[row.id]?.count ?? 0)
      }
      .padding(.leading, CGFloat(row.depth) * 12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(LibraryRowMarker(.tag(row.name)))
      .help("\(row.name) · Drag onto a tag to nest, or drag left to return to the top level.")
      .tag(Source.tag(row.name))
      .contextMenu { TagMenu(tag: row.name, sidebar: true) }
    }
    .transaction {
      $0.disablesAnimations = true
      $0.animation = nil
    }
    .onChange(of: s.catalog.tagNodes) { old, new in
      // Reveal moved tags even when their new parent was collapsed.
      for (key, node) in new ?? [:] where old?[key]?.parent != node.parent {
        if let parent = node.parent { collapsed.remove(parent) }
      }
      collapsed.formIntersection((new ?? [:]).values.compactMap(\.parent))
    }
    .onChange(of: s.library?.root) { collapsed.removeAll() }
  }
}

// Let the disclosure button handle its own click instead of forwarding it
// to the list's row selection.
struct SidebarDisclosure: NSViewRepresentable {
  let name: String
  let collapsed: Bool
  let toggle: () -> Void

  final class DisclosureButton: NSButton {
    var toggle: (() -> Void)?
    @objc func activate() { toggle?() }
  }
  func makeNSView(context: Context) -> DisclosureButton {
    let button = DisclosureButton()
    button.isBordered = false
    button.refusesFirstResponder = true
    button.imagePosition = .imageOnly
    button.target = button
    button.action = #selector(DisclosureButton.activate)
    button.contentTintColor = .secondaryLabelColor
    button.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
    return button
  }

  func updateNSView(_ button: DisclosureButton, context: Context) {
    button.toggle = toggle
    button.image = NSImage(
      systemSymbolName: collapsed ? "chevron.right" : "chevron.down", accessibilityDescription: nil)
    button.setAccessibilityLabel((collapsed ? "Expand " : "Collapse ") + name)
  }
}

struct TagPlacement: View {
  @EnvironmentObject private var s: Store
  let original: String?
  @ViewState private var name: String
  @ViewState private var parent: String?
  @ViewState private var inherit = true

  init(name: String?, parent: String?) {
    original = name
    _name = State(initialValue: name ?? "")
    _parent = State(initialValue: parent)
  }

  var body: some View {
    let tags = s.tags
    let excluded = original.map { s.catalog.tagBranch($0) } ?? []
    let duplicate = original == nil && tags.contains { $0.canonical == name.canonical }
    let validParent = parent.map { tags.contains($0) && !excluded.contains($0.canonical) } ?? true
    let valid =
      !name.clean.isEmpty && !duplicate && validParent && (original.map(tags.contains) ?? true)
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 14) {
        Text(original == nil ? "New Tag" : "Move “\(name)”").font(.title3.bold())
        if original == nil {
          TextField("Tag name", text: $name).textFieldStyle(.roundedBorder)
          if duplicate {
            Text("This tag already exists. Use Move Tag to change its parent.").foregroundStyle(
              .secondary)
          }
        }
        Picker("Parent tag", selection: $parent) {
          Text("Top level").tag(nil as String?)
          ForEach(tags.filter { !excluded.contains($0.canonical) }, id: \.self) { choice in
            Text(choice).tag(Optional(choice))
          }
        }
        if let parent {
          HStack {
            Circle().fill(s.color(parent)).frame(width: 10, height: 10)
            if s.catalog.colors[name.canonical] != nil {
              Toggle("Use parent color", isOn: $inherit)
            } else {
              Text("Inherits the color of “\(parent)”.").foregroundStyle(Color.mutedInk)
            }
          }
        }
      }.padding([.horizontal, .top], 20)
      Footer(valid: valid) {
        s.configure { catalog in
          if catalog.placeTag(name, under: parent), parent != nil && inherit {
            catalog.colors[name.canonical] = nil
          }
        }
      }
    }.frame(width: 395).background(Color.paperPanel)
      .onAppear {
        inherit =
          original == nil || s.catalog.parentTag(of: name) == nil
          || s.catalog.colors[name.canonical] == nil
      }
  }
}

/// Stays in place above the settings footer even when the section header scrolls away.
@MainActor final class SidebarDropZone: ObservableObject {
  @Published var active = false
  weak var anchor: NSView?
  var boundsInWindow: NSRect? {
    guard let anchor, anchor.window != nil else { return nil }
    return anchor.convert(anchor.bounds, to: nil)
  }
}

struct SidebarDropTarget: View {
  @ObservedObject var zone: SidebarDropZone
  var body: some View {
    ZStack {
      Anchor(zone: zone)
      if zone.active {
        Label("Top level", systemImage: "arrow.up.left")
          .font(.callout.weight(.semibold))
          .foregroundStyle(Color.pine)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Color.paperPanel)
          .overlay {
            RoundedRectangle(cornerRadius: 7)
              .strokeBorder(
                Color.pine.opacity(0.65), style: StrokeStyle(lineWidth: 1, dash: [5, 3])
              )
              .padding(4)
          }
      }
    }.allowsHitTesting(false)
  }

  private struct Anchor: NSViewRepresentable {
    let zone: SidebarDropZone
    func makeNSView(context: Context) -> NSView {
      let anchor = NSView()
      zone.anchor = anchor
      return anchor
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
  }
}
