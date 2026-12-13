import Foundation
import PDFKit
import Testing

@testable import PaperTreeCore

private let sample =
  "We measure the movement of tree canopies and compare seasonal changes across sites."

@Test func extractsLabelledAbstractsAndStopsAtHeadings() {
  for header in [
    "Abstract\n", "ABSTRACT: ", "Abstract—", "Abstract. ", "A B S T R A C T\r\n", "Abstract | ",
  ] {
    for end in [
      "1 Introduction", "I. INTRODUCTION", "Introduction", "Index Terms—trees", "Keywords: trees",
      "CCS Concepts", "ACM Reference Format:",
    ] {
      let source = "Paper title\nAuthor name\n\(header)\(sample)\n\(end)\nOther text."
      #expect(PaperAbstract.extract(from: source) == sample)
    }
  }
}

@Test func ignoresFrontMatterAndUnlabelledText() {
  #expect(PaperAbstract.extract(from: "This abstract describes a paper.\n" + sample) == nil)
  #expect(PaperAbstract.extract(from: "Abstracting with credit is permitted.\n" + sample) == nil)
  #expect(
    PaperAbstract.extract(from: "Abstract\nKeywords: trees\n1 Introduction\n" + sample) == nil)
  #expect(PaperAbstract.extract(from: "Introduction\n" + sample) == nil)
  let thesis =
    "Abstract of the thesis . . . . . 7\nBackground . . . 9\nABSTRACT OF THE THESIS\n" + sample
    + "\nChapter 1\nIntroduction"
  #expect(PaperAbstract.extract(from: thesis) == sample)
  let parallel = "A B S T R A C T\nKeywords:\nForest\nSeasons\n" + sample + "\n1. Introduction"
  #expect(PaperAbstract.extract(from: parallel) == sample)
}

@Test func cleansWrappedLinesAndPreservesUnicode() {
  #expect(PaperAbstract.extract(from: "Abstract: " + sample + " Keywords: optics") == sample)
  let wrapped =
    "Abstract\nWe measure the move-\nment of tree canopies and compare\nseasonal changes across sites.\n\nSome other section"
  #expect(PaperAbstract.extract(from: wrapped) == sample)
  let chinese = "我们使用连续采集的森林图像分析树冠活动，比较了不同地点的季节性变化并评估了测量结果的一致性。"
  #expect(PaperAbstract.extract(from: "摘 要：\(chinese)\n关键词：森林") == chinese)
}

@Test func cachedDetailsStayWithTheRightPaperAndFileVersion() throws {
  let index = try SearchIndex(url: nil)
  let a = Paper()
  let b = Paper()
  try index.update(a, notes: "My own notes")
  try index.update(b, notes: "Separate notes")
  let body = "Abstract\n" + sample + "\n1 Introduction"
  try index.indexPDF(a.id, stamp: "v1", body: body, marks: [])
  try index.indexPDF(
    b.id, stamp: "v1", body: "", marks: [Highlight(page: 1, text: "Abstract: " + sample)])
  let first = try index.preview(a.id, stamp: "v1")
  #expect(PaperAbstract.extract(from: first.body) == sample)
  #expect(first.notes == "My own notes")
  #expect(try index.preview(b.id, stamp: "v1").body.clean.isEmpty)
  #expect(try index.preview(b.id, stamp: "v1").notes == "Separate notes")
  #expect(try index.preview(a.id, stamp: "v2").body.isEmpty)
  #expect(try index.preview(a.id, stamp: "v2").notes == "My own notes")
}

@Test func readsAbstractAfterCoverWithoutEditingPDF() throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(
    UUID().uuidString + ".pdf")
  defer { try? FileManager.default.removeItem(at: file) }
  var rect = CGRect(x: 0, y: 0, width: 600, height: 700)
  let ctx = try #require(CGContext(file as CFURL, mediaBox: &rect, nil))
  for page in [["Conference proceedings"], ["Abstract", sample, "1 Introduction", "Other text."]] {
    ctx.beginPDFPage(nil)
    for (i, text) in page.enumerated() {
      ctx.textPosition = CGPoint(x: 40, y: 600 - i * 22)
      let line = CTLineCreateWithAttributedString(
        NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 11)]))
      CTLineDraw(line, ctx)
    }
    ctx.endPDFPage()
  }
  ctx.closePDF()
  let original = try Data(contentsOf: file)
  #expect(PaperAbstract.readPDF(at: file) == sample)
  #expect(try Data(contentsOf: file) == original)
}
