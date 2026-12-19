import Foundation
import Testing

@testable import PaperTreeCore

@Test func sharedReaderFixturesDecodeAsMacLibraryRecords() throws {
  let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs/fixtures")
  let catalog = try JSONDecoder().decode(
    Catalog.self, from: Data(contentsOf: folder.appendingPathComponent("catalog.json")))
  let paper = try JSONDecoder().decode(
    Paper.self, from: Data(contentsOf: folder.appendingPathComponent("metadata.json")))
  #expect(paper.file == "Revised Paper.pdf")
  #expect(paper.displayTags == ["DNS", "TCP"])
  #expect(catalog.venueName(paper.venue) == "NSDI")
  #expect(catalog.folders.first.map { paper.collections.contains($0.id) } == true)
  #expect(catalog.tagNodes?["tcp"]?.parent == "networks")
}
