import Foundation
import PDFKit

package enum Reader {
  package static func inspect(_ url: URL) throws -> Paper {
    guard let doc = PDFDocument(url: url), !doc.isLocked, doc.pageCount > 0 else {
      throw Issue("Unreadable or locked PDF: " + url.lastPathComponent)
    }
    var p = Paper()
    p.hash = digest(try Data(contentsOf: url, options: .mappedIfSafe))
    let text = doc.page(at: 0)?.string ?? ""
    let attrs = doc.documentAttributes
    let name = (attrs?[PDFDocumentAttribute.titleAttribute] as? String)?.clean ?? ""
    p.title =
      name.isEmpty || name.canonical == "untitled"
      ? url.deletingPathExtension().lastPathComponent : name
    p.authors = (attrs?[PDFDocumentAttribute.authorAttribute] as? String)?.clean ?? ""
    (p.doi, p.arxiv) = Metadata.identifiers(text + "\n" + url.lastPathComponent)
    p.year = text.match(#"\b(19|20)\d{2}\b"#) ?? ""
    return p
  }
  package static func extract(_ url: URL) throws -> (String, [Highlight]) {
    guard let doc = PDFDocument(url: url), !doc.isLocked else {
      throw Issue("Could not read " + url.lastPathComponent)
    }
    var marks = [Highlight]()
    var body = ""
    for i in 0..<doc.pageCount {
      try Task.checkCancellation()
      autoreleasepool {
        guard let page = doc.page(at: i) else { return }
        if i > 0 { body += "\u{c}" }
        body += (page.string ?? "").replacingOccurrences(of: "\u{c}", with: "\n")
        for a in page.annotations {
          guard let kind = a.type,
            ["Highlight", "Text", "FreeText", "Underline", "StrikeOut"].contains(kind)
          else { continue }
          var parts = [String]()
          if ["Highlight", "Underline", "StrikeOut"].contains(kind) {
            let points = a.quadrilateralPoints?.map(\.pointValue) ?? []
            let rects = stride(from: 0, to: points.count - 3, by: 4).map { n in
              points[n..<(n + 4)].reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
                .offsetBy(dx: a.bounds.minX, dy: a.bounds.minY)
            }
            let text = (rects.isEmpty ? [a.bounds] : rects).compactMap {
              page.selection(for: $0)?.string?.clean
            }.joined(separator: " ")
            if !text.isEmpty { parts.append(text) }
          }
          if let note = a.contents?.clean, !note.isEmpty, !parts.contains(note) {
            parts.append(note)
          }
          // Image-only pages can have real highlights without selectable text.
          let highlight = kind == "Highlight"
          if highlight || !parts.isEmpty {
            marks.append(
              Highlight(page: i + 1, text: parts.joined(separator: "\n"), isHighlight: highlight))
          }
        }
      }
    }
    return (body, marks)
  }
}
