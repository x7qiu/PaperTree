import Foundation

extension SearchReader {
  package func count(
    matching rule: Filter, papers: [UUID: Paper], overview: LibraryOverview, revision: Int
  ) throws -> Int {
    let matches = try search(rule.query, scope: rule.scope, revision: revision).map { Set($0.keys) }
    var total = 0
    for paper in papers.values where !paper.trashed {
      try Task.checkCancellation()
      if rule.includes(paper, matching: matches, displayVenue: overview.venue(for: paper)) {
        total += 1
      }
    }
    return total
  }
}

extension Catalog {
  package func manualCollection(_ id: UUID) -> Folder? {
    folders.first { $0.id == id && $0.rule == nil }
  }
  package func canMoveCollection(_ id: UUID, under parent: UUID?) -> Bool {
    guard let folder = manualCollection(id), folder.parent != parent else { return false }
    guard let parent else { return true }
    return manualCollection(parent) != nil && !descendants(of: id).contains(parent)
  }

  /// Membership and child links use the collection ID, so only this link changes.
  @discardableResult
  package mutating func moveCollection(_ id: UUID, under parent: UUID?) -> Bool {
    guard canMoveCollection(id, under: parent),
      let index = folders.firstIndex(where: { $0.id == id })
    else { return false }
    folders[index].parent = parent
    return true
  }

  package struct CollectionRow: Identifiable {
    package let folder: Folder
    package let depth: Int
    package let hasChildren: Bool
    package var id: UUID { folder.id }
  }

  package func visibleCollectionRows(expanded: Set<UUID>) -> [CollectionRow] {
    let children = Dictionary(grouping: folders.filter { $0.rule == nil }, by: \.parent)
    var rows = [CollectionRow]()
    var seen = Set<UUID>()
    func appendChildren(of parent: UUID?, depth: Int) {
      for folder in children[parent] ?? [] where seen.insert(folder.id).inserted {
        rows.append(CollectionRow(folder: folder, depth: depth, hasChildren: children[folder.id] != nil))
        if expanded.contains(folder.id) { appendChildren(of: folder.id, depth: depth + 1) }
      }
    }
    appendChildren(of: nil, depth: 0)
    return rows
  }
}
