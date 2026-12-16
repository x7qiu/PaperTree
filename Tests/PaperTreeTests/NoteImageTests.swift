import Foundation
import Testing

@testable import PaperTreeCore

@Test func noteImagesStayInsideTheCurrentPaper() throws {
  let fm = FileManager.default
  let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? fm.removeItem(at: temp) }
  let library = try Library(temp)
  let paper = library.directory(UUID())
  let other = library.directory(UUID())
  let bytes = Data([137, 80, 78, 71])
  let path = try NoteImage.save(bytes, in: paper)
  #expect(path.hasPrefix("Images/") && path.hasSuffix(".png"))
  #expect(NoteImage.read(path, in: paper) == bytes)
  #expect(NoteImage.read(path, in: other) == nil)
  #expect(NoteImage.read("Images/../" + path, in: paper) == nil)
  #expect(NoteImage.read("https://example.com/picture.png", in: paper) == nil)
  try fm.createDirectory(at: other, withIntermediateDirectories: true)
  try fm.createSymbolicLink(
    at: other.appendingPathComponent("Images"),
    withDestinationURL: paper.appendingPathComponent("Images"))
  #expect(NoteImage.read(path, in: other) == nil)
  #expect(throws: Issue.self) { _ = try NoteImage.save(bytes, in: other) }
  try fm.createSymbolicLink(
    at: paper.appendingPathComponent("Images/linked.png"),
    withDestinationURL: paper.appendingPathComponent(path))
  #expect(NoteImage.read("Images/linked.png", in: paper) == nil)
}
