import Foundation

/// Sidebar assignments are additive. Undo applies the inverse only to the
/// papers whose membership actually changed, preserving later edits.
package struct PaperDrop {
  package enum Target {
    case tag(String)
    case collection(UUID)
  }

  package let target: Target
  package let ids: Set<UUID>

  package init(_ target: Target, row: UUID, selection: Set<UUID>) {
    self.init(target, ids: selection.contains(row) ? selection : [row])
  }

  package init(_ target: Target, ids: Set<UUID>) {
    self.target = target
    self.ids = ids
  }

  package func affectedIDs(in papers: [UUID: Paper], adding: Bool = true) -> Set<UUID> {
    let contains: (Paper) -> Bool
    switch target {
    case .tag(let name):
      let key = name.canonical
      contains = { $0.tags.contains { $0.canonical == key } }
    case .collection(let folder):
      contains = { $0.collections.contains(folder) }
    }
    return ids.filter { id in
      guard let paper = papers[id], !paper.trashed else { return false }
      return contains(paper) != adding
    }
  }

  package func changes(in papers: [UUID: Paper], adding: Bool = true) -> [UUID: Paper] {
    var updates = [UUID: Paper]()
    var edit = TagAssignments()
    if case .tag(let tag) = target {
      if adding { edit.add(tag) } else { edit.remove(tag) }
    }
    for id in affectedIDs(in: papers, adding: adding) {
      guard var paper = papers[id] else { continue }
      switch target {
      case .tag: paper.tags = edit.applying(to: paper.tags)
      case .collection(let folder):
        if adding { paper.collections.insert(folder) } else { paper.collections.remove(folder) }
      }
      updates[id] = paper
    }
    return updates
  }
}

extension Catalog {
  package func manualCollection(_ id: UUID) -> Folder? {
    folders.first { $0.id == id && $0.rule == nil }
  }
}
