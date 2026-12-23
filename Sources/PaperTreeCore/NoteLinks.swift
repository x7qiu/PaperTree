import Foundation

extension Paper {
  package var noteCitationLabel: String {
    let names = authors.split(separator: ";").compactMap { part -> String? in
      let name = String(part).clean
      if name.isEmpty { return nil }
      if let comma = name.firstIndex(of: ",") { return String(name[..<comma]).clean }
      return name.split(whereSeparator: \.isWhitespace).last.map(String.init)
    }
    let author: String
    switch names.count {
    case 0: author = title.clean.isEmpty ? "Untitled" : title.clean
    case 1: author = names[0]
    case 2: author = names.joined(separator: " & ")
    default: author = names[0] + " et al."
    }
    return [author, year.clean].filter { !$0.isEmpty }.joined(separator: ", ")
      .split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  package var noteCitation: String {
    var label = noteCitationLabel
    for symbol in ["\\", "[", "]", "`", "*", "_", "$"] {
      label = label.replacingOccurrences(of: symbol, with: "\\" + symbol)
    }
    return "[\(label)](papertree://paper/\(id.uuidString))"
  }
}

/// One result per target and Markdown paragraph. Line numbers are one-based
/// in both Foundation and CodeMirror, independent of Unicode character widths.
package struct NoteBacklink: Equatable, Identifiable {
  package let source: UUID
  package let target: UUID
  package let heading: String
  package let excerpt: String
  package let firstLine: Int
  package let lastLine: Int
  package let block: Int
  package var id: String { "\(source)/\(block)/\(target)" }

  package static func parse(_ text: String, source: UUID) -> [Self] {
    guard text.localizedCaseInsensitiveContains("papertree://paper/"),
      let markdown = try? AttributedString(
        markdown: text, options: .init(appliesSourcePositionAttributes: true))
    else { return [] }

    var result = [Self]()
    var block: Int?
    var isHeading = false
    var heading = ""
    var content = ""
    var first = Int.max
    var last = 0
    var targets = [UUID: Int]()
    func finish() {
      guard let block else { return }
      if isHeading { heading = String(content.clean.prefix(120)) }
      guard first <= last else { return }
      for (target, offset) in targets {
        // Keep the linked phrase in view even near the end of a long paragraph.
        let position = String.Index(utf16Offset: offset, in: content)
        let start = content.index(position, offsetBy: -95, limitedBy: content.startIndex)
          ?? content.startIndex
        let slice = content[start...].prefix(240)
        let excerpt = (start == content.startIndex ? "" : "…")
          + slice.split(whereSeparator: \.isWhitespace).joined(separator: " ")
          + (slice.endIndex == content.endIndex ? "" : "…")
        result.append(Self(source: source, target: target, heading: heading, excerpt: excerpt,
          firstLine: first, lastLine: last, block: block))
      }
    }
    for run in markdown.runs {
      guard let intent = run.presentationIntent?.components.first else { continue }
      if block != intent.identity {
        finish()
        block = intent.identity
        if case .header = intent.kind { isHeading = true } else { isHeading = false }
        first = Int.max
        last = 0
        targets.removeAll()
        content = ""
      }
      if let pos = run.markdownSourcePosition {
        first = min(first, pos.startLine)
        last = max(last, pos.endLine)
      }
      if let url = run.link, url.scheme?.lowercased() == "papertree",
        url.host?.lowercased() == "paper", url.pathComponents.count == 2,
        let id = UUID(uuidString: url.lastPathComponent), id != source, targets[id] == nil
      {
        targets[id] = content.utf16.count
      }
      content += String(markdown[run.range].characters)
    }
    finish()
    return result
  }

  /// An open tab may contain edits made since the last index update.
  package func resolved(in text: String) -> Self? {
    let candidates = Self.parse(text, source: source).filter { $0.target == target }
    let exact = candidates.filter { $0.excerpt == excerpt }
    return (exact.isEmpty ? candidates : exact).min { a, b in
      if (a.heading == heading) != (b.heading == heading) { return a.heading == heading }
      return abs(a.firstLine - firstLine) < abs(b.firstLine - firstLine)
    }
  }
}
