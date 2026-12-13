import Foundation
import PDFKit
import Testing

@testable import PaperTreeCore

private func withLibrary(_ test: (Library) throws -> Void) throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(
    "PaperTreeTests-" + UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  try test(Library(root))
}

@Test func nestedMembershipAndTrash() throws {
  let root = Folder("AI")
  let child = Folder("NLP", parent: root.id)
  let other = Folder("Methods")
  var c = Catalog()
  c.folders = [root, child, other]
  var p = Paper()
  p.collections = [child.id, other.id]
  p.file = "source.pdf"
  #expect(!c.descendants(of: root.id).isDisjoint(with: p.collections))
  p.collections.remove(child.id)
  #expect(p.collections.contains(other.id))
  p.trashed = true
  let restored = try JSONDecoder().decode(Paper.self, from: JSONEncoder().encode(p))
  #expect(restored.trashed && restored.file == "source.pdf" && restored.collections == [other.id])
}

@Test func filtersAndTags() {
  var p = Paper()
  p.venue = "NeurIPS"
  p.year = "2024"
  p.tags = " AI, Ai ,  ethics, ".tagList
  #expect(p.tags == ["AI", "ethics"])
  var f = Filter()
  f.tags = "ai, ethics"
  f.venue = "icml, neurips"
  f.from = "2024"
  f.to = "2025"
  f.state = .unread
  #expect(f.includes(p, matching: nil))
  #expect(!f.includes(p, matching: []))
  p.year = "2023"
  #expect(!f.includes(p, matching: nil))
  p.year = "2025"
  p.state = .finished
  #expect(!f.includes(p, matching: nil))
}

@Test func duplicateAndPathSafety() throws {
  var a = Paper()
  var b = Paper()
  #expect(!a.duplicates(b))
  a.doi = "10.1111/ABC"
  b.doi = "10.1111/abc"
  #expect(a.duplicates(b))
  b.doi = ""
  a.hash = "same"
  b.hash = "same"
  #expect(a.duplicates(b))
  a.title = "../unsafe:/" + String(repeating: "树", count: 200)
  let name = a.filename("{title}")
  #expect(!name.contains("/") && name.utf8.count < 255)
  try withLibrary { lib in
    a.file = "../../file.pdf"
    #expect(lib.pdf(a) == nil)
  }
}

@Test func bibTeXRoundTrip() throws {
  let source = #"""
    @inproceedings{abc,
     title={{NASA} and {Mars} \& Flight}, author="A. First and B. Second", year=2024,
     booktitle={ICML}, doi={10.1109/ab}, keywords={Mars, Flight}
    }
    @article{def,title="Another paper",journal={JMLR},year={2023}}
    """#
  let papers = BibTeX.parse(source)
  #expect(papers.count == 2)
  let first = try #require(papers.first)
  #expect(first.first == "A. First")
  #expect(first.title == "{NASA} and {Mars} & Flight")
  #expect(papers.last?.venue == "JMLR")
  let p = try #require(BibTeX.parse(BibTeX.export(first)).first)
  #expect(
    p.authors == first.authors && p.title == first.title && p.tags == first.tags && p.year == "2024"
  )
  #expect(BibTeX.parse("@misc{bad, title=").isEmpty)
}

@Test func metadataFixtures() throws {
  let ids = Metadata.identifiers("arXiv:2402.12345v1 doi:10.1000/XYZ.1.")
  #expect(ids.0 == "10.1000/XYZ.1" && ids.1 == "2402.12345")
  let json =
    #"{"message":{"title":["Test"],"author":[{"family":"Li","given":"A"}],"published":{"date-parts":[[2025,5]]},"container-title":["ICLR"],"abstract":"<p>Text</p>"}}"#
  let p = try Metadata.crossref(Data(json.utf8))
  #expect(
    p.title == "Test" && p.authors == "A Li" && p.year == "2025" && p.venue == "ICLR"
      && p.abstract == "Text")
  let xml =
    "<feed xmlns='http://www.w3.org/2005/Atom'><entry><title>New paper</title><author><name>Author</name></author><published>2024-04-01</published></entry></feed>"
  let q = try Metadata.atom(Data(xml.utf8))
  #expect(q.title == "New paper" && q.year == "2024" && q.first == "Author")
}

@Test func conflictingEditsPreserved() throws {
  try withLibrary { lib in
    let url = lib.notes(UUID())
    let first = Data("First".utf8)
    let second = Data("Second".utf8)
    let other = Data("Other".utf8)
    try lib.save(first, to: url, expected: nil)
    try lib.save(second, to: url, expected: first)
    #expect(throws: Issue.self) { try lib.save(other, to: url, expected: first) }
    #expect(try lib.read(url) == second)
    let versions = try lib.versions(url).map { try Data(contentsOf: $0) }
    #expect(Set(versions) == Set([first, second, other]))
  }
}

@Test func rebuildOnSecondDevice() throws {
  try withLibrary { lib in
    var p = Paper()
    p.title = "Graph learning"
    p.tags = ["neural"]
    p.venue = "KDD"
    let folder = Folder("Graphs")
    p.collections.insert(folder.id)
    var settings = Catalog()
    settings.folders = [folder]
    _ = try lib.write(settings, to: lib.settings, expected: nil)
    _ = try lib.write(p, to: lib.record(p.id), expected: nil)
    try lib.save(Data("notes about sparsity".utf8), to: lib.notes(p.id), expected: nil)
    try withLibrary { other in
      let target = other.root.appendingPathComponent("copy")
      try FileManager.default.copyItem(at: lib.root, to: target)
      let second = try Library(target)
      #expect(try second.list() == [p.id])
      let loaded = try second.loadPaper(p.id).0
      #expect(loaded == p)
      let idx = try SearchIndex(url: nil)
      try idx.update(loaded, notes: String(contentsOf: second.notes(p.id), encoding: .utf8))
      #expect(try idx.matches("graph spars") == [p.id])
      #expect(try idx.matches("graph absent") == [])
      try idx.indexPDF(
        p.id, stamp: "1", body: "convolutions", marks: [Highlight(page: 3, text: "research")])
      try idx.update(p, notes: "revised")
      #expect(try idx.matches("research convol neural revised") == [p.id])
      #expect(try idx.matches("sparsity") == [])
      #expect(try idx.cached(p.id)?.1.first?.page == 3)
    }
  }
}

@Test func pdfCopyRenameAndAnnotation() throws {
  try withLibrary { lib in
    let url = lib.root.appendingPathComponent("original.pdf")
    var bounds = CGRect(x: 0, y: 0, width: 400, height: 600)
    let ctx = try #require(CGContext(url as CFURL, mediaBox: &bounds, nil))
    ctx.beginPDFPage(nil)
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: "Spectral learning", attributes: [.font: NSFont.systemFont(ofSize: 18)]))
    ctx.textPosition = CGPoint(x: 50, y: 400)
    CTLineDraw(line, ctx)
    ctx.endPDFPage()
    ctx.closePDF()
    var p = try Reader.inspect(url)
    p.year = "2025"
    p.title = "Spectral learning"
    try lib.attach(url, to: &p, pattern: "{title}")
    let original = try lib.write(p, to: lib.record(p.id), expected: nil)
    let renamed = try lib.rename(p, pattern: "{year}-{title}", expected: original).0
    let pdf = try #require(lib.pdf(renamed))
    let doc = try #require(PDFDocument(url: pdf))
    let page = try #require(doc.page(at: 0))
    let mark = PDFAnnotation(
      bounds: CGRect(x: 45, y: 395, width: 180, height: 28), forType: .highlight,
      withProperties: nil)
    mark.contents = "Check proof"
    page.addAnnotation(mark)
    #expect(doc.write(to: pdf))
    let (body, marks) = try Reader.extract(pdf)
    #expect(body.contains("Spectral"))
    #expect(marks.first?.page == 1 && marks.first?.text.contains("Check proof") == true)
    #expect(try Reader.extract(url).1.isEmpty)
    #expect(renamed.file == "2025-Spectral learning.pdf")
  }
}

@Test func journalExportAndIdentifierNormalization() throws {
  let p = try #require(
    BibTeX.parse(
      "@article{ref,title={A},journal={Journal of Tests},doi={https://doi.org/10.1111/ABC}}"
    ).first)
  let output = BibTeX.export(p)
  #expect(output.hasPrefix("@article"))
  #expect(output.contains("journal = {Journal of Tests}"))
  var b = Paper()
  b.doi = "10.1111/abc"
  #expect(p.duplicates(b))
}

@Test func staleMetadataCannotReplaceRecentChanges() throws {
  try withLibrary { lib in
    var p = Paper()
    p.title = "Original"
    let url = lib.record(p.id)
    let first = try lib.write(p, to: url, expected: nil)
    p.title = "Edited"
    _ = try lib.write(p, to: url, expected: first)
    p.title = "Stale"
    #expect(throws: Issue.self) { _ = try lib.write(p, to: url, expected: first) }
    #expect(try lib.loadPaper(p.id).0.title == "Edited")
    #expect(lib.versions(url).count == 3)
  }
}

@Test func globalTagRenameAndRemovalPersist() throws {
  try withLibrary { lib in
    var tagged = Paper()
    var trashed = Paper()
    var other = Paper()
    tagged.tags = ["Design, History", "Art", "Unrelated"]
    tagged.title = "First"
    tagged.favorite = true
    trashed.trashed = true
    trashed.tags = ["art"]
    other.tags = ["Art Tools"]
    var rule = Filter()
    rule.tags = "Art"
    var catalog = Catalog()
    catalog.colors["art"] = 4
    catalog.folders = [Folder("Watch", rule: rule), Folder("Manual")]
    tagged.collections = [catalog.folders[1].id]
    let settings = try lib.write(catalog, to: lib.settings, expected: nil)
    let papers = Dictionary(uniqueKeysWithValues: [tagged, trashed, other].map { ($0.id, $0) })
    let original = try papers.mapValues { try lib.write($0, to: lib.record($0.id), expected: nil) }
    try lib.save(Data("keep".utf8), to: lib.notes(tagged.id), expected: nil)
    let change = try TagChange(
      tag: "art", renameTo: "  Network, Analysis  ", papers: papers, catalog: catalog)
    #expect(change.papers.count == 2)
    #expect(!change.merging)
    #expect(change.smartCount == 1)
    #expect(change.updating(rule).tags.tagList == ["Network, Analysis"])
    try lib.apply(change, metadata: original, catalogData: settings)

    let reopened = try Library(lib.root)
    let after = try papers.mapValues { try reopened.loadPaper($0.id).0 }
    let bytes = try papers.mapValues { try reopened.loadPaper($0.id).1 }
    let updatedData = try Data(contentsOf: reopened.settings)
    let updated = try JSONDecoder().decode(Catalog.self, from: updatedData)
    #expect(updated.colors == ["network, analysis": 4])
    #expect(updated.folders[0].rule?.includes(after[tagged.id]!, matching: nil) == true)
    #expect(bytes[other.id] == original[other.id])
    #expect(after[trashed.id]?.tags == ["Network, Analysis"])
    #expect(after[trashed.id]?.trashed == true)
    #expect(after[tagged.id]?.tags == ["Design, History", "Network, Analysis", "Unrelated"])

    let removal = try TagChange(
      tag: "Network, Analysis", renameTo: nil, papers: after, catalog: updated)
    #expect(removal.unfilteredCount == 1)
    #expect(removal.catalog.folders.first?.rule == Filter())
    #expect(removal.catalog.colors.isEmpty)
    try reopened.apply(removal, metadata: bytes, catalogData: updatedData)
    let saved = try reopened.loadPaper(tagged.id).0
    tagged.tags = ["Design, History", "Unrelated"]
    #expect(saved == tagged)
    #expect(try reopened.loadPaper(trashed.id).0.tags.isEmpty)
    #expect(try reopened.read(reopened.notes(tagged.id)) == Data("keep".utf8))
    #expect(try reopened.list().count == 3)
    #expect(reopened.versions(reopened.record(tagged.id)).count == 3)
  }
}

@Test func tagMergeAndCaseOnlyRename() throws {
  var first = Paper()
  var second = Paper()
  first.tags = ["Old", "Design, History", "Destination"]
  second.tags = ["OLD"]
  let papers = [first.id: first, second.id: second]
  var c = Catalog()
  c.colors = ["old": 2, "destination": 6]
  var f = Filter()
  f.tags = "Old, Destination"
  f.query = "Old"
  f.from = "2024"
  c.folders = [Folder("Saved", rule: f)]
  let merge = try TagChange(tag: "old", renameTo: "destination", papers: papers, catalog: c)
  #expect(merge.merging)
  #expect(merge.papers[first.id]?.tags == ["Destination", "Design, History"])
  #expect(merge.papers[second.id]?.tags == ["Destination"])
  #expect(merge.catalog.colors == ["destination": 6])
  #expect(merge.updating(f).tags == "Destination")
  #expect(merge.updating(f).query == f.query)
  #expect(merge.updating(f).from == "2024")
  let capitalization = try TagChange(tag: "Old", renameTo: "OLD", papers: papers, catalog: c)
  #expect(!capitalization.merging)
  #expect(capitalization.papers[first.id]?.tags.first == "OLD")
  #expect(capitalization.catalog.colors == c.colors)
  #expect(throws: Issue.self) {
    _ = try TagChange(tag: "Old", renameTo: "  ", papers: papers, catalog: c)
  }
}

@Test func quotedFolderTagsRoundTrip() throws {
  var p = Paper()
  p.tags = ["Design, History", "Research (Drafts, Ideas, Notes)", "Say \"hi\""]
  p.key = "example"
  p.title = "Research"
  #expect(p.tags.tagInput.tagList == p.tags)
  #expect(BibTeX.parse(BibTeX.export(p)).first?.tags == p.tags)
  let entry = p.tags.tagInput + ", extra"
  #expect(entry.tagFields.last == "extra")
  #expect((p.tags + "New, new".tagList).distinctTags == p.tags + ["New"])
}

@Test func globalTagChangeRejectsStaleLibrary() throws {
  try withLibrary { lib in
    var a = Paper()
    var b = Paper()
    a.tags = ["old"]
    b.tags = ["other"]
    let papers = [a.id: a, b.id: b]
    let original = try papers.mapValues { try lib.write($0, to: lib.record($0.id), expected: nil) }
    let change = try TagChange(tag: "old", renameTo: nil, papers: papers, catalog: Catalog())
    b.tags.append("old")
    _ = try lib.write(b, to: lib.record(b.id), expected: original[b.id])
    #expect(throws: Issue.self) { try lib.apply(change, metadata: original, catalogData: nil) }
    #expect(try lib.loadPaper(a.id).0 == a)
    #expect(try lib.loadPaper(b.id).0 == b)
    #expect(try lib.read(lib.settings) == nil)
  }
}

@Test func globalTagWriteFailureRestoresEarlierChanges() throws {
  try withLibrary { lib in
    var p = Paper()
    p.tags = ["Old"]
    let data = try lib.write(p, to: lib.record(p.id), expected: nil)
    let change = try TagChange(tag: "Old", renameTo: "New", papers: [p.id: p], catalog: Catalog())
    // Force the catalog backup to fail after the paper write.
    try Data().write(to: lib.root.appendingPathComponent("History"))
    #expect(throws: (any Error).self) {
      try lib.apply(change, metadata: [p.id: data], catalogData: nil)
    }
    #expect(try lib.read(lib.record(p.id)) == data)
    #expect(try lib.read(lib.settings) == nil)
  }
}
