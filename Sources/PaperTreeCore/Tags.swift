import Foundation

// Tags on papers are stored as an array. Only text-entry fields and BibTeX
// need delimiters. Quote names with commas so folder names round-trip.
extension Array where Element == String {
  package var distinctTags: [String] {
    var seen = Set<String>()
    return map(\.clean).filter { !$0.isEmpty && seen.insert($0.canonical).inserted }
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

extension Catalog {
  package func colorSlot(for tag: String) -> Int {
    colors[tag.canonical] ?? Int(tag.utf8.reduce(UInt8(0), &+))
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
    guard !updates.isEmpty else { throw Issue("This tag is no longer in the library.") }
    papers = updates
    var after = catalog
    after.colors[old] = nil
    if let target {
      after.colors[target.canonical] = catalog.colorSlot(for: existing ?? tag)
    }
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
    var saved: [(url: URL, before: Data, after: Data)] = []
    do {
      for id in change.papers.keys.sorted() {
        guard let original = metadata[id], let paper = change.papers[id] else { throw stale }
        let url = record(id)
        let after = try write(paper, to: url, expected: original)
        saved.append((url, original, after))
      }
      _ = try write(change.catalog, to: settings, expected: catalogData)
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
