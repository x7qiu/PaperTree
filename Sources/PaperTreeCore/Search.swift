import Foundation

package enum SearchScope: String, Codable, CaseIterable {
  case everything = "Everything"
  case titles = "Title & Author"
  case metadata = "Metadata"
  case pdf = "PDF Content"
  case notes = "Notes & Highlights"

  var fields: [SearchField] {
    switch self {
    case .everything: return SearchField.allCases
    case .titles: return [.title, .author]
    case .metadata: return [.title, .author, .tag, .venue, .year, .identifier, .abstract]
    case .pdf: return [.pdf, .references]
    case .notes: return [.notes, .highlight, .comment]
    }
  }
}

enum SearchField: String, CaseIterable {
  case title, author, tag, venue, year, identifier, abstract, notes, highlight, comment, pdf,
    references

  var weight: Int {
    switch self {
    case .title: 50
    case .author: 30
    case .tag: 25
    case .identifier: 22
    case .abstract: 15
    case .notes: 12
    case .year, .venue: 10
    case .highlight, .comment: 8
    case .pdf: 2
    case .references: 1
    }
  }

  var label: String { self == .pdf ? "PDF" : rawValue.capitalized }
}

package struct SearchHit {
  package let score: Int
  package let source: String
  package let excerpt: String
  package let matched: String
}

struct SearchTerm {
  let text: String
  let phrase: Bool
  let fields: [SearchField]

  // Only recognize known prefixes. Colons in a DOI or URL remain ordinary text.
  static func parse(_ text: String, scope: SearchScope) -> [Self] {
    var result: [Self] = []
    var value = ""
    var quoted = false
    var phrase = false
    func finish() {
      defer {
        value = ""
        phrase = false
      }
      guard !value.isEmpty else { return }
      var fields = scope.fields
      if let colon = value.firstIndex(of: ":"),
        let field = SearchField(rawValue: value[..<colon].lowercased())
      {
        fields = field == .pdf ? SearchScope.pdf.fields : [field]
        value = String(value[value.index(after: colon)...])
      }
      if !value.clean.isEmpty {
        result.append(Self(text: value.clean, phrase: phrase, fields: fields))
      }
    }
    for c in text {
      if c == "\"" || c == "“" || c == "”" {
        quoted.toggle()
        phrase = true
      } else if c.isWhitespace && !quoted {
        finish()
      } else {
        value.append(c)
      }
    }
    finish()
    return result
  }

  static func words(_ text: String) -> [String] {
    text.canonical.split { !$0.isLetter && !$0.isNumber }.map(String.init)
  }

  // A single insertion, deletion, replacement, or adjacent transposition.
  // Keep identifiers and short technical abbreviations exact.
  func corrections(in vocabulary: Set<String>) -> [String] {
    let word = text.canonical
    guard !phrase, (5...32).contains(word.count), word.allSatisfy(\.isLetter),
      !vocabulary.contains(word)
    else { return [] }
    let a = Array(word)
    return vocabulary.filter { candidate in
      guard abs(candidate.count - a.count) <= 1 else { return false }
      let b = Array(candidate)
      let i = zip(a, b).prefix(while: { $0 == $1 }).count
      if a.count != b.count {
        return a.count > b.count ? a[(i + 1)...] == b[i...] : a[i...] == b[(i + 1)...]
      }
      guard i < a.count else { return false }
      if a[(i + 1)...] == b[(i + 1)...] { return true }
      return i + 1 < a.count && a[i] == b[i + 1] && a[i + 1] == b[i]
        && a[(i + 2)...] == b[(i + 2)...]
    }.sorted()
  }

  // Index both "high-speed" and "highspeed". For titles, also retain
  // deliberate capitalization such as "eXpress Data Path" and "Datagram TLS".
  static func aliases(_ text: String, title: Bool) -> String {
    var aliases = Set<String>()
    let pieces = text.split { !$0.isLetter && !$0.isNumber && !$0.isHyphen }
    for piece in pieces where piece.contains(where: \.isHyphen) {
      let joined = piece.filter { !$0.isHyphen }
      if joined.count >= 3 { aliases.insert(String(joined)) }
    }
    if title {
      for clause in text.split(whereSeparator: { ":,;–—".contains($0) }) {
        let words = clause.split { !$0.isLetter && !$0.isNumber }
        for (i, word) in words.enumerated() where word.contains(where: \.isUppercase) {
          let capitals = word.filter(\.isUppercase)
          if capitals.count == 1, capitals.first != word.first {
            let initialism =
              capitals
              + words.dropFirst(i + 1).prefix(while: { $0.first?.isUppercase == true }).compactMap(
                \.first)
            if initialism.count >= 3 { aliases.insert(String(initialism)) }
          }
          if i > 0, (2...5).contains(word.count), word.allSatisfy(\.isUppercase),
            let previous = words[i - 1].first, previous.isUppercase, words[i - 1].count > 2
          {
            aliases.insert(String(previous) + word)
          }
        }
      }
    }
    return aliases.sorted().joined(separator: " ")
  }
}

extension Character {
  fileprivate var isHyphen: Bool { self == "-" || self == "‐" || self == "‑" }
}
