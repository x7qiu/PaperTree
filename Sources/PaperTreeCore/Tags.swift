import Foundation

// Tags on papers are stored as an array. Only text-entry fields and BibTeX
// need delimiters. Quote names with commas so folder names round-trip.
extension Array where Element == String {
  package var distinctTags: [String] {
    var seen = Set<String>()
    return map(\.clean).filter { !$0.isEmpty && seen.insert($0.canonical).inserted }
  }

  package var alphabetizedTags: [String] {
    distinctTags.sorted { $0.canonical.localizedStandardCompare($1.canonical) == .orderedAscending }
  }

  package var tagInput: String {
    map { name in
      guard name.contains(",") || name.contains("\"") else { return name }
      return "\"" + name.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }.joined(separator: ", ")
  }
}

extension String {
  // Keep the unfinished last field so autocomplete replaces only that field.
  package var tagFields: [String] {
    var fields: [String] = []
    var field = ""
    var quoted = false
    var i = startIndex
    while i < endIndex {
      let c = self[i]
      formIndex(after: &i)
      if c == "\"" && quoted {
        if i < endIndex && self[i] == "\"" {
          field.append(c)
          formIndex(after: &i)
        } else {
          quoted = false
        }
      } else if c == "\"" && field.clean.isEmpty {
        quoted = true
      } else if c == "," && !quoted {
        fields.append(field.clean)
        field = ""
      } else {
        field.append(c)
      }
    }
    return fields + [field.clean]
  }

  package var tagList: [String] { tagFields.distinctTags }
}

/// Edits are deltas, so untouched tags on a mixed selection stay on their
/// original papers. A dropped name is always one tag, even with commas.
package struct TagAssignments {
  private var additions = [String: String]()
  private var removals = Set<String>()
  package init() {}

  package mutating func add(_ tag: String) {
    guard !tag.clean.isEmpty else { return }
    additions[tag.canonical] = tag.clean
    removals.remove(tag.canonical)
  }

  package mutating func remove(_ tag: String) {
    additions[tag.canonical] = nil
    removals.insert(tag.canonical)
  }

  package func applying(to tags: [String]) -> [String] {
    let kept = tags.filter { !removals.contains($0.canonical) }
    let updated = (kept + additions.values).distinctTags
    // Avoid unnecessary metadata writes just to change the display order.
    return Set(updated.map(\.canonical)) == Set(tags.map(\.canonical))
      ? tags : updated.alphabetizedTags
  }

  package func counts(for papers: [Paper]) -> [String: Int] {
    var counts = [String: Int]()
    for paper in papers {
      for key in Set(applying(to: paper.tags).map(\.canonical)) {
        counts[key, default: 0] += 1
      }
    }
    return counts
  }

  package func available(in library: [String], selected: [Paper]) -> [String] {
    (library + selected.flatMap(\.tags) + additions.values).alphabetizedTags
  }
}

/// Only tags explicitly created or arranged in the sidebar need a node.
/// Keys and parent links use the same canonical form as paper tags.
package struct TagNode: Codable, Equatable {
  package let name: String
  package var parent: String?
}

/// Each visible tag has one stable identity, even when a move changes
/// its indentation or turns a leaf into a parent.
package struct TagRow: Identifiable, Equatable {
  package let id: String
  package let name: String
  package let depth: Int
  package let hasChildren: Bool
}

extension Catalog {
  package func visibleTagRows(_ tags: [String], collapsed: Set<String>) -> [TagRow] {
    let children = Dictionary(grouping: tags.alphabetizedTags) {
      parentTag(of: $0)?.canonical ?? ""
    }
    var rows = [TagRow]()
    func appendChildren(of parent: String, depth: Int) {
      for name in children[parent] ?? [] {
        let key = name.canonical
        let branch = children[key] != nil
        rows.append(TagRow(id: key, name: name, depth: depth, hasChildren: branch))
        if branch && !collapsed.contains(key) { appendChildren(of: key, depth: depth + 1) }
      }
    }
    appendChildren(of: "", depth: 0)
    return rows
  }

  package func parentTag(of tag: String) -> String? {
    guard let parent = tagNodes?[tag.canonical]?.parent else { return nil }
    return tagNodes?[parent]?.name
  }

  package func tagBranch(_ tag: String) -> Set<String> {
    var branch: Set<String> = [tag.canonical]
    guard let nodes = tagNodes else { return branch }
    var pending = Array(branch)
    while let key = pending.popLast() {
      for (child, node) in nodes where node.parent == key && branch.insert(child).inserted {
        pending.append(child)
      }
    }
    return branch
  }

  package func canMoveTag(_ tag: String, under parent: String?) -> Bool {
    guard !tag.clean.isEmpty, parentTag(of: tag)?.canonical != parent?.canonical else {
      return false
    }
    guard let parent else { return true }
    return !parent.clean.isEmpty && !tagBranch(tag).contains(parent.canonical)
  }

  @discardableResult
  package mutating func placeTag(_ tag: String, under parent: String?) -> Bool {
    guard !tag.clean.isEmpty else { return false }
    var nodes = tagNodes ?? [:]
    if let parent {
      guard !parent.clean.isEmpty, !tagBranch(tag).contains(parent.canonical) else { return false }
      if nodes[parent.canonical] == nil {
        nodes[parent.canonical] = TagNode(name: parent.clean, parent: nil)
      }
    }
    nodes[tag.canonical] = TagNode(name: tag.clean, parent: parent?.canonical)
    tagNodes = nodes
    return true
  }

  package func colorSlot(for tag: String) -> Int {
    var current = tag
    var seen = Set<String>()
    while seen.insert(current.canonical).inserted {
      if let slot = colors[current.canonical] { return slot }
      guard let parent = parentTag(of: current) else { break }
      current = parent
    }
    return Int(current.utf8.reduce(UInt8(0), &+))
  }

  // Keep children on rename. On deletion promote them one level. When merging
  // into a descendant, first lift that destination out of the old branch.
  fileprivate mutating func replaceTag(_ tag: String, with target: String?, merging: Bool) {
    let old = tag.canonical
    let new = target?.canonical
    let oldColor = colors[old]
    let destinationColor = target.map { colorSlot(for: $0) }
    if !merging, let target {
      colors[target.canonical] = oldColor ?? (parentTag(of: tag) == nil ? colorSlot(for: tag) : nil)
    }
    if old != new { colors[old] = nil }
    guard var nodes = tagNodes, let original = nodes[old] else { return }
    if let target {
      let key = target.canonical
      if !merging {
        nodes[key] = TagNode(name: target, parent: original.parent)
      } else if nodes[key] == nil {
        nodes[key] = TagNode(name: target, parent: nil)
      } else if tagBranch(tag).contains(key) {
        nodes[key]?.parent = original.parent
        colors[key] = destinationColor
      }
    }
    if old != new {
      nodes[old] = nil
      for key in nodes.keys where nodes[key]?.parent == old {
        nodes[key]?.parent = new ?? original.parent
      }
    }
    tagNodes = nodes.isEmpty ? nil : nodes
  }
}

/// The confirmation sheet and the writer use the same set of changes.
/// A nil destination means removal. A blank rename is never a deletion.
package struct TagChange {
  package let original: String
  package let destination: String?
  package let merging: Bool
  package let papers: [UUID: Paper]
  package let catalog: Catalog
  package let smartCount: Int
  package let unfilteredCount: Int

  package init(tag: String, renameTo proposed: String?, papers all: [UUID: Paper], catalog: Catalog)
    throws
  {
    let old = tag.canonical
    guard !old.isEmpty, proposed?.clean.isEmpty != true else { throw Issue("Enter a tag name.") }
    let name = proposed?.clean
    let existing = name.flatMap { candidate -> String? in
      guard candidate.canonical != old else { return nil }
      if let node = catalog.tagNodes?[candidate.canonical] { return node.name }
      return all.values.flatMap(\.tags).filter { $0.canonical == candidate.canonical }.sorted()
        .first
    }
    let target = existing ?? name
    original = tag
    destination = target
    merging = existing != nil
    var updates = [UUID: Paper]()
    for var paper in all.values where paper.tags.contains(where: { $0.canonical == old }) {
      paper.tags = Self.replace(in: paper.tags, old: old, new: target)
      updates[paper.id] = paper
    }
    guard !updates.isEmpty || catalog.tagNodes?[old] != nil else {
      throw Issue("This tag is no longer in the library.")
    }
    papers = updates
    var after = catalog
    after.replaceTag(tag, with: target, merging: merging)
    var affected = 0
    var unfiltered = 0
    for i in after.folders.indices {
      guard var rule = after.folders[i].rule,
        rule.tags.tagList.contains(where: { $0.canonical == old })
      else { continue }
      rule.tags = Self.replace(in: rule.tags.tagList, old: old, new: target).tagInput
      after.folders[i].rule = rule
      affected += 1
      if !rule.active { unfiltered += 1 }
    }
    self.catalog = after
    smartCount = affected
    unfilteredCount = unfiltered
  }

  private static func replace(in tags: [String], old: String, new: String?) -> [String] {
    var inserted = false
    return tags.compactMap { tag in
      guard tag.canonical == old || tag.canonical == new?.canonical else { return tag }
      guard !inserted else { return nil }
      inserted = true
      return new
    }
  }

  package func updating(_ filter: Filter) -> Filter {
    var result = filter
    if filter.tags.tagList.contains(where: { $0.canonical == original.canonical }) {
      result.tags =
        Self.replace(in: filter.tags.tagList, old: original.canonical, new: destination).tagInput
    }
    return result
  }
}

/// A drag targets the selection only if the row under the pointer belongs to it.
package struct TagDrop {
  package let tag: String
  package let ids: Set<UUID>

  package init(tag: String, row: UUID, selection: Set<UUID>) {
    self.tag = tag
    ids = selection.contains(row) ? selection : [row]
  }

  package init(tag: String, ids: Set<UUID>) {
    self.tag = tag
    self.ids = ids
  }

  // Apply a delta to the current records. Undo leaves unrelated edits intact.
  package func changes(in papers: [UUID: Paper], adding: Bool = true) -> [UUID: Paper] {
    var updates = [UUID: Paper]()
    var edit = TagAssignments()
    if adding { edit.add(tag) } else { edit.remove(tag) }
    for id in ids {
      guard var paper = papers[id], !paper.trashed else { continue }
      let tags = edit.applying(to: paper.tags)
      guard tags != paper.tags else { continue }
      paper.tags = tags
      updates[id] = paper
    }
    return updates
  }
}

extension Library {
  /// Preflight the entire snapshot, including previously unrelated papers that
  /// could have acquired this tag through sync. Never overwrite a newer edit.
  package func apply(_ change: TagChange, metadata: [UUID: Data], catalogData: Data?) throws {
    let stale = Issue(
      "The library changed. Refresh and review the affected papers before trying again.")
    guard Set(try list()) == Set(metadata.keys), try read(settings) == catalogData else {
      throw stale
    }
    for (id, data) in metadata {
      guard try read(record(id)) == data else { throw stale }
    }
    try writeTagUpdates(change.papers, metadata: metadata) {
      _ = try write(change.catalog, to: settings, expected: catalogData)
    }
  }

  /// Keep a multi-paper edit together, including when a later write fails.
  package func writeTagUpdates(
    _ updates: [UUID: Paper], metadata: [UUID: Data],
    finish: () throws -> Void = {}
  ) throws {
    let stale = Issue("A selected paper changed. Refresh the library and try again.")
    var saved: [(url: URL, before: Data, after: Data)] = []
    do {
      for id in updates.keys.sorted() {
        guard let original = metadata[id], let paper = updates[id], paper.id == id else {
          throw stale
        }
        let url = record(id)
        let after = try write(paper, to: url, expected: original)
        saved.append((url, original, after))
      }
      try finish()
    } catch {
      var failed = 0
      for item in saved.reversed() {
        do { try save(item.before, to: item.url, expected: item.after) } catch { failed += 1 }
      }
      if failed > 0 {
        throw Issue(
          "Tag update interrupted. Could not restore \(failed) records. Review their metadata history before retrying."
        )
      }
      throw error
    }
  }
}
