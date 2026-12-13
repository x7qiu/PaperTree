import Foundation
import PDFKit

/// Find a labelled abstract in the front matter. Do not present a guessed
/// excerpt from the introduction as the author's abstract.
package enum PaperAbstract {
  private static let heading = try! NSRegularExpression(
    pattern:
      #"(?im)^[\t ]*(?:[0-9]+[.)]?\h+)?(?:a\h*b\h*s\h*t\h*r\h*a\h*c\h*t(?:\h+of\h+(?:the\h+)?(?:thesis|dissertation))?\b|摘\h*要)(?:\h*[.:：|—–−-]\h*|\h+|$)"#
  )
  private static let boundary = try! NSRegularExpression(
    pattern: #"""
      (?imx) (?: ^\h*(?:
        (?:(?:[0-9]+|[ivx]+)[.)]?\s+)?
        (?:intro\h*duction|background|motivation|overview|preliminaries|related\h+work|references|methods|summary|conclusion)\h*[.:—–-]?\h*$
        | (?:1|I)[.)]?\h+(?-i:[A-Z])[^\n]{1,65}$
        | (?:key\h*words?|eywords|index\h+terms|ccs\h+concepts|categories\h+and\h+subject\h+descriptors
          |general\h+terms|ACM\h+reference\h+format|(?:table\h+of\h+)?contents|permanent\h+id\h+of\h+this\h+document
          |chapter\h+1$|permission\h+to\h+make|this\h+work\h+is\h+licensed|network\h+and\h+distributed\h+system\h+security
          |extended\h+version\.|figure\h+\d+[:.]|copyright|©|关键词|关键字|引言|绪论)(?=\W|$)
        | (?:1|I)[.)]?\s*(?:intro\h*duction|background|overview|motivation)\b
        | (?:introduction|keywords|index\h+terms)\h*[:—–-]
      ) | (?<=[.!?])\h+(?:key\h*words?\h*[:—–-]|index\h+terms\h*[:—–-]|(?:1|I)[.)]?\h+introduction\b) )
      """#)

  package static func extract(from text: String) -> String? {
    guard !text.isEmpty else { return nil }
    let front = String(text.prefix(24_000))
      .replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
      .replacingOccurrences(of: "\u{00AD}", with: "")
    for match in heading.matches(in: front, range: NSRange(front.startIndex..., in: front)) {
      guard let range = Range(match.range, in: front) else { continue }
      var content = String(front[range.upperBound...].prefix(5_000)).clean
      // Skip a contents-page entry and an adjacent short keywords column.
      if content.prefix(100).contains(". . .") || content.hasPrefix("...") { continue }
      if content.match(#"(?i)^key\s*words\s*:\h*\n"#) != nil {
        let lines = content.components(separatedBy: "\n")
        guard let start = lines.prefix(20).firstIndex(where: { $0.count > 65 }), start > 0 else {
          continue
        }
        let labels = lines[1..<start].joined(separator: "\n")
        guard
          boundary.firstMatch(in: labels, range: NSRange(labels.startIndex..., in: labels)) == nil
        else { continue }
        content = lines[start...].joined(separator: "\n")
      }
      if content.prefix(600).contains("\nby\n"),
        let chair = content.range(
          of: #"(?im)^professor[^\n]*chair\h*$(?:\nprofessor[^\n]*chair\h*$)?"#,
          options: .regularExpression)
      {
        content = String(content[chair.upperBound...]).clean
      }
      let end = boundary.firstMatch(in: content, range: NSRange(content.startIndex..., in: content))
      if let end, let boundaryRange = Range(end.range, in: content) {
        content = String(content[..<boundaryRange.lowerBound]).clean
      } else if let gap = content.range(of: #"\n\h*\n"#, options: .regularExpression) {
        content = String(content[..<gap.lowerBound]).clean
      } else if content.count > 3_000 {
        continue
      }
      // Remove page numbers and trailing diagram labels after a complete sentence.
      content =
        content.replacingOccurrences(
          of: #"(?im)^\h*(?:[ivx]{1,6}|[0-9]{1,3})\h*$"#, with: "", options: .regularExpression
        ).clean
      if let footer = content.range(
        of: #"(?<=[.!?])\n(?:[^\n]{1,32}\n){3}|(?<=[.!?])\n[^\n]{1,60}\n[^\n]{1,35}$"#,
        options: .regularExpression)
      {
        content = String(content[..<footer.lowerBound])
      }
      guard (40...4_000).contains(content.count), content.filter(\.isLetter).count >= 25 else {
        continue
      }
      return
        content
        .replacingOccurrences(
          of: #"(?<=\p{Ll})-\h*\n\h*(?=\p{Ll})"#, with: "", options: .regularExpression
        )
        .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    return nil
  }

  package static func mayHaveMixedColumns(_ abstract: String) -> Bool {
    abstract.count > 2400 && abstract.match(#"[.!?。！？][”’\]"]?$"#) == nil
  }

  /// Second pass for covers and interleaved columns.
  /// PDFKit's plain text can alternate lines from the left and right columns.
  package static func readPDF(at url: URL) -> String? {
    guard let document = PDFDocument(url: url), !document.isLocked else { return nil }
    var pages = [String]()
    for n in 0..<min(4, document.pageCount) {
      guard !Task.isCancelled, let page = document.page(at: n) else { return nil }
      let text = page.string ?? ""
      pages.append(text)
      guard heading.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil else {
        continue
      }
      let bounds = page.bounds(for: .cropBox)
      let left = CGRect(
        x: bounds.minX, y: bounds.minY, width: bounds.width * 0.5, height: bounds.height)
      if let column = page.selection(for: left)?.string,
        let result = extract(from: column),
        result.match(#"[.!?。！？][”’\]"]?$"#) != nil,
        result.count >= 150,
        column.match(#"(?im)^\h*(?:1|I)[.)]?\h+introduction\b"#) != nil
      {
        return result
      }
    }
    guard let result = extract(from: pages.joined(separator: "\n")), !mayHaveMixedColumns(result)
    else { return nil }
    return result
  }
}
