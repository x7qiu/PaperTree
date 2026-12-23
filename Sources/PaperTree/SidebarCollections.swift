import PaperTreeCore
import SwiftUI

/// Keep a row's identity stable when its depth changes, as in SidebarTags.
struct SidebarCollections: View {
  @EnvironmentObject private var s: Store
  @ViewState private var expanded = Set<UUID>()

  var body: some View {
    ForEach(s.catalog.visibleCollectionRows(expanded: expanded)) { row in
      HStack(spacing: 6) {
        if row.hasChildren {
          SidebarDisclosure(name: row.folder.name, collapsed: !expanded.contains(row.id)) {
            if !expanded.insert(row.id).inserted { expanded.remove(row.id) }
          }.frame(width: 16, height: 22)
        } else {
          Color.clear.frame(width: 16, height: 22)
        }
        Image(systemName: "folder")
        Text(verbatim: row.folder.name).lineLimit(1).truncationMode(.tail)
        Spacer(minLength: 3)
        SidebarCount(count: s.overview.collectionMembers[row.id]?.count ?? 0)
      }
      .padding(.leading, CGFloat(row.depth) * 12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(LibraryRowMarker(.collection(row.id)))
      .help("\(row.folder.name) · Drag onto a collection to nest, or drag left to return to the top level.")
      .tag(Source.folder(row.id))
      .contextMenu { FolderActions(folder: row.folder) }
    }
    .transaction { $0.disablesAnimations = true }
    .onChange(of: s.catalog.folders) { old, new in
      // Reveal a moved branch, including when its destination used to be a leaf.
      expanded.formIntersection(new.compactMap(\.parent))
      for folder in new where folder.rule == nil {
        if let parent = folder.parent, old.first(where: { $0.id == folder.id })?.parent != parent {
          expanded.insert(parent)
        }
      }
    }
    .onChange(of: s.library?.root) { expanded.removeAll() }
  }
}

struct SmartCollectionCount: View {
  @EnvironmentObject private var s: Store
  let rule: Filter
  @ViewState private var count: Int?

  var body: some View {
    let request = s.countRequest(for: rule)
    Group {
      if let count {
        SidebarCount(count: count)
      } else {
        Text("—").font(.caption).foregroundStyle(.secondary)
          .accessibilityLabel("Count unavailable")
      }
    }
    .task(id: request, priority: .utility) {
      // Coalesce changes during imports and PDF indexing.
      try? await Task.sleep(for: .milliseconds(150))
      guard !Task.isCancelled else { return }
      let result = try? await s.smartCount(request)
      if !Task.isCancelled { count = result }
    }
  }
}
