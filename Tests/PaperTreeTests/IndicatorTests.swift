import Foundation
import PDFKit
import Testing

@testable import PaperTreeCore

@Test func previousLibraryIgnoresOnlyTheReadingCondition() throws {
  let encoder = JSONEncoder()
  let decoder = JSONDecoder()
  var paper = Paper()
  paper.title = "Saved paper"
  paper.tags = ["Ecology"]
  paper.year = "2024"
  paper.favorite = true
  var record = try #require(
    JSONSerialization.jsonObject(with: encoder.encode(paper)) as? [String: Any])
  record["state"] = "Finished"
  let restored = try decoder.decode(
    Paper.self, from: JSONSerialization.data(withJSONObject: record))
  #expect(restored == paper)
  let saved = try #require(
    JSONSerialization.jsonObject(with: encoder.encode(restored)) as? [String: Any])
  #expect(saved["state"] == nil)
  let legacy = #"{"query":"","tags":"Ecology","venue":"","from":"2023","to":"","state":"Unread"}"#
  let rule = try decoder.decode(Filter.self, from: Data(legacy.utf8))
  #expect(rule.includes(restored, matching: nil))
  #expect(!rule.includes(Paper(), matching: nil))
  #expect(!String(decoding: try encoder.encode(rule), as: UTF8.self).contains("state"))
  let only = legacy.replacingOccurrences(of: "2023", with: "").replacingOccurrences(
    of: "Ecology", with: "")
  let unfiltered = try decoder.decode(Filter.self, from: Data(only.utf8))
  #expect(!unfiltered.active)
}

@Test func distinguishesPDFHighlightsFromCommentsAndUnderlines() throws {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent(
    UUID().uuidString + ".pdf")
  defer { try? FileManager.default.removeItem(at: url) }
  let document = PDFDocument()
  let page = PDFPage()
  document.insert(page, at: 0)
  func annotate(_ type: PDFAnnotationSubtype, _ y: CGFloat, _ comment: String?) {
    let a = PDFAnnotation(
      bounds: CGRect(x: 40, y: y, width: 140, height: 18), forType: type, withProperties: nil)
    a.contents = comment
    page.addAnnotation(a)
  }
  annotate(.text, 50, "Review this")
  annotate(.underline, 100, "Another comment")
  #expect(document.write(to: url))
  let comments = try Reader.extract(url).1
  #expect(comments.count == 2)
  #expect(comments.filter(\.isHighlight).isEmpty)
  annotate(.highlight, 150, nil)
  annotate(.highlight, 200, "Important")
  #expect(document.write(to: url))
  let (body, marks) = try Reader.extract(url)
  #expect(marks.filter(\.isHighlight).count == 2)
  #expect(marks.contains { $0.isHighlight && $0.text.isEmpty })
  let index = try SearchIndex(url: nil)
  let paper = Paper()
  try index.update(paper, notes: "")
  try index.indexPDF(paper.id, stamp: "1", body: body, marks: marks)
  let stored = try index.cached(paper.id)
  let cached = try #require(stored)
  #expect(cached.0 == "1")
  #expect(cached.1 == marks)
  try index.indexPDF(paper.id, stamp: "2", body: body, marks: comments)
  #expect(try index.cached(paper.id)?.1.contains(where: \.isHighlight) == false)
  #expect(try index.matches("Review") == [paper.id])
}
