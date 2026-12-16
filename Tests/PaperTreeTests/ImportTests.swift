import Foundation
import Testing

@testable import PaperTreeCore

@Test func importDistinguishesPossibleMatchesFromIdentifiers() throws {
  var existing = Paper()
  existing.title = "A Study of Networks"
  var candidate = Paper()
  candidate.title = "a study of networks"
  let papers = [existing.id: existing]
  #expect(ImportMatch.find(in: papers, incoming: candidate)?.reason == .title)
  #expect(!existing.duplicates(candidate))
  var alternate = Paper()
  alternate.title = "Earlier version"
  alternate.arxiv = "2401.12345v1"
  alternate.doi = "10.1000/EXAMPLE"
  alternate.hash = "abc"
  let all = [existing.id: existing, alternate.id: alternate]
  candidate.arxiv = "2401.12345v3"
  #expect(ImportMatch.find(in: all, incoming: candidate)?.reason == .arxiv)
  candidate.doi = "https://doi.org/10.1000/example"
  #expect(ImportMatch.find(in: all, incoming: candidate)?.reason == .doi)
  candidate.hash = alternate.hash
  #expect(ImportMatch.find(in: all, incoming: candidate)?.reason == .originalFile)
  #expect(ImportMatch.find(in: all, incoming: candidate)?.existing.id == alternate.id)
  #expect(ImportMatch.find(in: all, incoming: Paper()) == nil)
}

@Test func replacingDetailsKeepsPersonalDataAndFillsOnlySuppliedFields() throws {
  var existing = Paper()
  existing.title = "Draft"
  existing.authors = "Existing Author"
  existing.doi = "10.1010/abc"
  existing.key = "saved-key"
  existing.hash = "saved-hash"
  existing.file = "old.pdf"
  existing.tags = ["Important"]
  existing.related = [UUID()]
  existing.favorite = true
  existing.trashed = true
  existing.collections = [UUID()]
  let folder = UUID()
  let bib = try #require(
    BibTeX.parse("@article{new,title={Final},year={2026},doi={10.1010/abc},keywords={new}}").first)
  let match = try #require(ImportMatch.find(in: [existing.id: existing], incoming: bib))
  let updated = match.replacement(from: bib, updateDetails: true, folder: folder)
  var expected = existing
  expected.trashed = false
  expected.collections.insert(folder)
  expected.title = "Final"
  expected.year = "2026"
  expected.publicationType = "article"
  #expect(updated == expected)
  existing.trashed = false
  #expect(match.replacement(from: bib, updateDetails: false, folder: nil) == existing)
}

private func withReplacement(_ test: (Library, Paper, Data, URL) throws -> Void) throws {
  let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: temp) }
  let lib = try Library(temp.appendingPathComponent("Library"))
  var paper = Paper()
  paper.title = "Paper"
  paper.tags = ["Systems"]
  paper.file = "custom name.pdf"
  paper.hash = digest(Data("original import".utf8))
  let record = try lib.write(paper, to: lib.record(paper.id), expected: nil)
  try Data("annotated".utf8).write(to: #require(lib.pdf(paper)))
  try Data("notes".utf8).write(to: lib.notes(paper.id))
  let file = temp.appendingPathComponent("new.pdf")
  try Data("revised".utf8).write(to: file)
  try test(lib, paper, record, file)
}

@Test func replacementPreservesAnnotatedVersionAndSource() throws {
  try withReplacement { lib, paper, record, file in
    let destination = try #require(lib.pdf(paper))
    let data = try Data(contentsOf: file)
    let (updated, saved) = try lib.replacePDF(
      from: file, hash: digest(data), for: paper, expected: record,
      originalStamp: lib.stamp(destination))
    var expected = paper
    expected.hash = digest(data)
    #expect(updated == expected)
    #expect(try lib.loadPaper(paper.id).0 == updated)
    #expect(try lib.list() == [paper.id])
    #expect(try lib.read(destination) == data)
    #expect(try lib.read(file) == data)
    #expect(try lib.read(lib.notes(paper.id)) == Data("notes".utf8))
    let history = lib.previousPDFs(paper.id)
    let copies = try lib.fm.contentsOfDirectory(at: history, includingPropertiesForKeys: nil)
    #expect(copies.count == 1)
    #expect(try lib.read(copies[0]) == Data("annotated".utf8))
    _ = try lib.replacePDF(
      from: file, hash: digest(data), for: updated, expected: saved,
      originalStamp: lib.stamp(destination))
    #expect(try lib.fm.contentsOfDirectory(atPath: history.path).count == 1)
  }
}

@Test func changingEitherFileOrTheRecordCancelsReplacement() throws {
  try withReplacement { lib, paper, record, file in
    let destination = try #require(lib.pdf(paper))
    let stamp = lib.stamp(destination)
    let hash = digest(try Data(contentsOf: file))
    #expect(throws: Issue.self) {
      _ = try lib.replacePDF(
        from: file, hash: "different", for: paper, expected: record, originalStamp: stamp)
    }
    #expect(throws: Issue.self) {
      _ = try lib.replacePDF(
        from: file, hash: hash, for: paper, expected: record, originalStamp: stamp - 1)
    }
    #expect(throws: Issue.self) {
      _ = try lib.replacePDF(
        from: file, hash: hash, for: paper, expected: Data(), originalStamp: stamp)
    }
    #expect(try lib.read(destination) == Data("annotated".utf8))
    #expect(try lib.read(lib.record(paper.id)) == record)
    try Data("cannot create history here".utf8).write(to: lib.previousPDFs(paper.id))
    #expect(throws: (any Error).self) {
      _ = try lib.replacePDF(
        from: file, hash: hash, for: paper, expected: record, originalStamp: stamp)
    }
    #expect(try lib.read(destination) == Data("annotated".utf8))
    #expect(try lib.read(lib.record(paper.id)) == record)
  }
}

@Test func failedMetadataCommitRestoresOriginalPDF() throws {
  try withReplacement { lib, paper, record, file in
    let destination = try #require(lib.pdf(paper))
    let hash = digest(try Data(contentsOf: file))
    let history = lib.history(lib.record(paper.id))
    try lib.fm.moveItem(at: history, to: history.appendingPathExtension("saved"))
    try Data("block metadata history creation".utf8).write(to: history)
    #expect(throws: (any Error).self) {
      _ = try lib.replacePDF(
        from: file, hash: hash, for: paper, expected: record, originalStamp: lib.stamp(destination))
    }
    #expect(try lib.read(destination) == Data("annotated".utf8))
    #expect(try lib.read(lib.record(paper.id)) == record)
    #expect(try lib.fm.contentsOfDirectory(atPath: lib.previousPDFs(paper.id).path).count == 1)
  }
}
