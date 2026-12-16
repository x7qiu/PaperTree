import Foundation
import Testing

@testable import PaperTreeCore

private func withSample(_ body: (Library, Paper, URL) throws -> Void) throws {
  let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: temp) }
  let lib = try Library(temp.appendingPathComponent("Sample Library"))
  var cat = Catalog()
  cat.placeTag("TCP", under: "Networks")
  cat.folders = [Folder("Reading")]
  _ = try lib.write(cat, to: lib.settings, expected: nil)
  var paper = Paper()
  paper.title = "网络 · Test"
  paper.tags = ["TCP"]
  paper.collections = [cat.folders[0].id]
  paper.file = "测试 paper.pdf"
  _ = try lib.write(paper, to: lib.record(paper.id), expected: nil)
  try Data("test pdf".utf8).write(to: #require(lib.pdf(paper)))
  let note = lib.notes(paper.id)
  try lib.save(Data("first".utf8), to: note, expected: nil)
  try lib.save(Data("latest".utf8), to: note, expected: Data("first".utf8))
  let images = lib.directory(paper.id).appendingPathComponent("Images")
  try lib.fm.createDirectory(at: images, withIntermediateDirectories: false)
  try Data("image".utf8).write(to: images.appendingPathComponent("example.png"))
  try body(lib, paper, temp)
}

private func verifySample(_ copy: Library, _ paper: Paper) throws {
  let (loaded, _) = try copy.loadPaper(paper.id)
  let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: copy.settings))
  #expect(loaded.tags == ["TCP"])
  #expect(loaded.collections == [catalog.folders[0].id])
  #expect(catalog.parentTag(of: "TCP") == "Networks")
  #expect(try copy.read(copy.notes(paper.id)) == Data("latest".utf8))
  #expect(copy.versions(copy.notes(paper.id)).count == 2)
  let pdf = try #require(copy.pdf(loaded))
  #expect(try copy.read(pdf) == Data("test pdf".utf8))
  #expect(
    try copy.read(copy.directory(paper.id).appendingPathComponent("Images/example.png"))
      == Data("image".utf8))
}

@Test func statisticsSeparateMissingPDFsFromUnattachedAndInvalidRecords() throws {
  try withSample { lib, paper, _ in
    let initial = try LibraryStatistics(lib)
    #expect(initial.papers == 1 && initial.problems.isEmpty)
    #expect(initial.bytes > 0)
    let file = try #require(lib.pdf(paper))
    try lib.fm.removeItem(at: file)
    let missing = try LibraryStatistics(lib)
    #expect(initial.bytes - missing.bytes == 8)
    #expect(missing.problems.first?.title == paper.title)
    var bib = Paper()
    bib.trashed = true
    _ = try lib.write(bib, to: lib.record(bib.id), expected: nil)
    let id = UUID()
    try lib.fm.createDirectory(at: lib.directory(id), withIntermediateDirectories: true)
    try Data("not JSON".utf8).write(to: lib.record(id))
    try lib.fm.createDirectory(at: lib.directory(UUID()), withIntermediateDirectories: true)
    let stats = try LibraryStatistics(lib)
    #expect(stats.papers == 1 && stats.trash == 1)
    #expect(stats.missing == 1 && stats.metadataOnly == 1 && stats.broken == 2)
    #expect(stats.problems.count == 3)
  }
}

@Test func libraryZIPRoundTripsHistoryAttachmentsAndCatalog() throws {
  try withSample { lib, paper, temp in
    let url = temp.appendingPathComponent("Backup.zip")
    try lib.backupZIP(to: url)
    let restore = temp.appendingPathComponent("Unpacked")
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    process.arguments = ["-x", "-k", url.path, restore.path]
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
    try verifySample(Library(restore.appendingPathComponent("Sample Library")), paper)
    try verifySample(lib, paper)
    #expect(throws: (any Error).self) { try lib.backupZIP(to: url) }
  }
}

@Test func libraryMoveKeepsSourceUntilVerifiedCopyOpensAndProtectsNewEdits() throws {
  try withSample { lib, paper, temp in
    let dest = temp.appendingPathComponent("New Location")
    let move = try lib.prepareMove(to: dest)
    let copy = try Library(dest)
    try verifySample(copy, paper)
    try verifySample(lib, paper)
    #expect(throws: (any Error).self) { try move.trashOriginal(afterOpening: lib) }
    try Data("changed".utf8).write(to: lib.notes(paper.id))
    #expect(throws: (any Error).self) { try move.trashOriginal(afterOpening: copy) }
    #expect(try lib.read(lib.notes(paper.id)) == Data("changed".utf8))
    try verifySample(copy, paper)
  }
}

@Test func transfersProtectExistingAndNestedLocations() throws {
  try withSample { lib, paper, temp in
    let taken = temp.appendingPathComponent("Existing")
    try Data("unrelated".utf8).write(to: taken)
    #expect(throws: (any Error).self) { _ = try lib.prepareMove(to: taken) }
    #expect(try lib.read(taken) == Data("unrelated".utf8))
    let link = temp.appendingPathComponent("Alias")
    try lib.fm.createSymbolicLink(at: link, withDestinationURL: lib.directory(paper.id))
    #expect(throws: (any Error).self) {
      _ = try lib.prepareMove(to: link.appendingPathComponent("Bad"))
    }
    #expect(throws: (any Error).self) {
      try lib.backupZIP(to: lib.root.appendingPathComponent("Bad.zip"))
    }
    try Data().write(to: lib.root.appendingPathComponent("Unrelated.txt"))
    #expect(throws: (any Error).self) {
      _ = try lib.prepareMove(to: temp.appendingPathComponent("New"))
    }
    try verifySample(lib, paper)
  }
}

@Test func emptyLibraryWithoutSettingsRemainsPortable() throws {
  let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: temp) }
  let lib = try Library(temp.appendingPathComponent("Empty"))
  let stats = try LibraryStatistics(lib)
  #expect(stats.papers == 0 && stats.bytes == 0 && stats.problems.isEmpty)
  try lib.backupZIP(to: temp.appendingPathComponent("Empty.zip"))
  let destination = temp.appendingPathComponent("Copy")
  _ = try lib.prepareMove(to: destination)
  #expect(lib.fm.fileExists(atPath: destination.appendingPathComponent("Papers").path))
  #expect(!lib.fm.fileExists(atPath: lib.settings.path))
}

@Test func transferRejectsLinksToExternalFiles() throws {
  try withSample { lib, paper, temp in
    let link = lib.directory(paper.id).appendingPathComponent("linked.txt")
    let external = temp.appendingPathComponent("private.txt")
    try Data("external".utf8).write(to: external)
    try lib.fm.createSymbolicLink(at: link, withDestinationURL: external)
    let zip = temp.appendingPathComponent("Backup.zip")
    #expect(throws: (any Error).self) { try lib.backupZIP(to: zip) }
    #expect(!lib.fm.fileExists(atPath: zip.path))
    #expect(throws: (any Error).self) {
      _ = try lib.prepareMove(to: temp.appendingPathComponent("Copy"))
    }
    #expect(try lib.read(external) == Data("external".utf8))
  }
}
