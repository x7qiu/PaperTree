import Foundation

/// Suggest complete venue names without changing any existing paper's spelling.
package func venueSuggestions(for query: String, in papers: [UUID: Paper], excluding id: UUID)
  -> [String]
{
  let term = query.canonical
  guard term.count >= 2 else { return [] }

  // Retain the most common saved spelling of each case-insensitive match.
  var matches: [String: [String: Int]] = [:]
  for paper in papers.values where paper.id != id && !paper.trashed {
    let name = paper.venue.clean
    let key = name.canonical
    guard key.contains(term) else { continue }
    matches[key, default: [:]][name, default: 0] += 1
  }
  let ranked = matches.compactMap { key, spellings -> (name: String, prefix: Bool, count: Int)? in
    guard
      let name = spellings.keys.min(by: {
        let a = spellings[$0, default: 0]
        let b = spellings[$1, default: 0]
        return a == b ? $0 < $1 : a > b
      }), name != query
    else { return nil }
    return (name, key.hasPrefix(term), spellings.values.reduce(0, +))
  }.sorted {
    if $0.prefix != $1.prefix { return $0.prefix }
    if $0.count != $1.count { return $0.count > $1.count }
    return $0.name.localizedStandardCompare($1.name) == .orderedAscending
  }
  return ranked.prefix(6).map(\.name)
}
