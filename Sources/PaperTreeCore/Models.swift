import CryptoKit
import Foundation

extension String {
  package var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
  package var canonical: String {
    clean.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current).lowercased()
  }
  package func match(_ pattern: String, group: Int = 0) -> String? {
    guard
      let m = try? NSRegularExpression(pattern: pattern).firstMatch(
        in: self, range: NSRange(startIndex..., in: self)),
      group < m.numberOfRanges, let range = Range(m.range(at: group), in: self)
    else { return nil }
    return String(self[range])
  }

}
package func digest(_ data: Data) -> String {
  SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}
package struct Issue: LocalizedError {
  let message: String
  package init(_ message: String) { self.message = message }
  package var errorDescription: String? { message }
}
package struct Paper: Codable, Identifiable, Equatable {
  package var id = UUID()
  package var title = "", authors = "", year = "", venue = "", abstract = "", doi = "", arxiv = "",
    key = ""
  package var publicationType: String?
  package var tags: [String] = []
  package var collections: Set<UUID> = [], related: Set<UUID> = []
  package var favorite = false, trashed = false
  package var added = Date()
  package var opened: Date?
  package var file = "", hash = ""
  package init() {}
  package var first: String { authors.components(separatedBy: ";").first?.clean ?? "" }
  package var surname: String {
    first.contains(",")
      ? String(first.prefix(while: { $0 != "," })) : first.components(separatedBy: " ").last ?? ""
  }
  package var displayTags: [String] { tags.alphabetizedTags }
  package var tagText: String { displayTags.joined(separator: ", ") }
  package var suggestedKey: String {
    let word = title.split(separator: " ").first(where: { $0.count > 3 }) ?? title.prefix(10)
    let key = (surname + year + word).filter { $0.isLetter || $0.isNumber }
    return key.isEmpty ? String(id.uuidString.prefix(8)) : String(key.prefix(60))
  }
  package func filename(_ pattern: String) -> String {
    let base = ["author": surname, "year": year, "title": title, "key": key, "venue": venue].reduce(
      pattern
    ) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
    var name = base.components(
      separatedBy: CharacterSet(charactersIn: "/:\\\n\r\t").union(.controlCharacters)
    ).joined(separator: "-").trimmingCharacters(in: CharacterSet(charactersIn: " ._-"))
    while name.utf8.count > 210 { name.removeLast() }
    return (name.isEmpty ? id.uuidString : name) + ".pdf"
  }
  package func duplicates(_ other: Paper) -> Bool {
    let a = Metadata.identifiers(doi).0
    let b = Metadata.identifiers(other.doi).0
    return (!hash.isEmpty && hash == other.hash) || (!a.isEmpty && a.canonical == b.canonical)
      || (!arxiv.isEmpty
        && arxiv.components(separatedBy: "v").first
          == other.arxiv.components(separatedBy: "v").first)
  }
  package mutating func apply(_ result: Paper) {
    if let type = result.publicationType { publicationType = type }
    for path in [\Paper.title, \.authors, \.year, \.venue, \.abstract, \.doi, \.arxiv]
    where !result[keyPath: path].clean.isEmpty {
      self[keyPath: path] = result[keyPath: path].clean
    }
  }
}
package struct Filter: Codable, Equatable {
  package var query = "", tags = "", venue = "", from = "", to = ""
  package init() {}
  // Absent in older Smart Collections and when searching everything.
  private var searchScope: SearchScope?
  package var scope: SearchScope {
    get { searchScope ?? .everything }
    set { searchScope = newValue == .everything ? nil : newValue }
  }
  package var active: Bool {
    !query.clean.isEmpty || !tags.clean.isEmpty || !venue.clean.isEmpty || !from.clean.isEmpty
      || !to.clean.isEmpty
  }
  package func includes(_ p: Paper, matching: Set<UUID>?, displayVenue: String? = nil) -> Bool {
    if let matching, !matching.contains(p.id) { return false }
    if let lower = Int(from), (Int(p.year) ?? -1) < lower { return false }
    if let upper = Int(to), (Int(p.year) ?? Int.max) > upper { return false }
    if !venue.tagList.isEmpty
      && !venue.tagList.contains(where: {
        p.venue.canonical.contains($0.canonical)
          || displayVenue?.canonical.contains($0.canonical) == true
      })
    {
      return false
    }
    return Set(tags.tagList.map(\.canonical)).isSubset(of: Set(p.tags.map(\.canonical)))
  }
}
package struct Folder: Codable, Identifiable, Equatable {
  package var id = UUID()
  package var name: String
  package var parent: UUID?
  package var rule: Filter?
  package init(_ name: String, parent: UUID? = nil, rule: Filter? = nil) {
    self.name = name
    self.parent = parent
    self.rule = rule
  }
}
package struct Catalog: Codable, Equatable {
  package var folders: [Folder] = []
  package var colors: [String: Int] = [:]
  // Optional so older, flat libraries open without a migration.
  package var tagNodes: [String: TagNode]?
  package var venueAliases: [String: String]?
  package var template =
    "# Summary\n\n## Research problem\n\n## Main contributions\n\n## Methodology\n\n## Key results\n\n## Limitations\n\n## My thoughts\n\n## Related papers\n\n## Ideas for future work\n"
  package var naming = "{author}_{year}_{title}"
  package var lookup = true
  package init() {}
  package func descendants(of id: UUID) -> Set<UUID> {
    var result: Set<UUID> = [id]
    while let next = folders.first(where: { f in
      !result.contains(f.id) && f.parent.map(result.contains) == true
    }) { result.insert(next.id) }
    return result
  }
}
package struct Highlight: Codable, Equatable {
  package let page: Int
  package let text: String
  package let isHighlight: Bool
  package init(page: Int, text: String, isHighlight: Bool = true) {
    self.isHighlight = isHighlight
    self.page = page
    self.text = text
  }
}
