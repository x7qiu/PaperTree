import Foundation
import Testing

@testable import PaperTreeCore

@Test func noteCitationsUseAuthorYearAndStableDestinations() throws {
  var p = Paper()
  p.year = "2025"
  p.authors = "Lovelace, Ada"
  #expect(p.noteCitationLabel == "Lovelace, 2025")
  p.authors += "; Grace Hopper"
  #expect(p.noteCitationLabel == "Lovelace & Hopper, 2025")
  p.authors += "; A. Example"
  #expect(p.noteCitationLabel == "Lovelace et al., 2025")
  #expect(p.noteCitation == "[Lovelace et al., 2025](papertree://paper/\(p.id))")
  p.authors = ""
  p.title = "A [paper] with *emphasis*"
  p.year = ""
  let link = try #require(NoteBacklink.parse(p.noteCitation, source: UUID()).first)
  #expect(link.target == p.id)
  #expect(link.excerpt == p.title)
}

@Test func noteLinksGroupByParagraphAndPreserveSectionAndLines() throws {
  let a = Paper(), b = Paper(), source = UUID()
  let text = """
    # Overview

    First 🌳 \(a.noteCitation) and \(a.noteCitation)
    across lines with \(b.noteCitation).

    ## Service **Discovery**
    - The first item \(a.noteCitation)
    - The second item \(a.noteCitation)
    """
  let links = NoteBacklink.parse(text, source: source)
  let matches = links.filter { $0.target == a.id }
  #expect(links.count == 4)
  #expect(matches.map(\.firstLine) == [3, 7, 8])
  #expect(matches.map(\.lastLine) == [4, 7, 8])
  #expect(matches.map(\.heading) == ["Overview", "Service Discovery", "Service Discovery"])
  #expect(matches.first?.excerpt.contains("across lines") == true)
  #expect(matches.first?.excerpt.contains("papertree://") == false)
  let shifted = try #require(matches.last?.resolved(in: "An earlier paragraph\n\n" + text))
  #expect(shifted.firstLine == 10)
  #expect(shifted.excerpt.contains("second item"))
}

@Test func noteLinksIgnoreExamplesImagesAndInvalidLinks() {
  let source = Paper(), other = Paper()
  let example = """
    `\(other.noteCitation)`

    ```markdown
    \(other.noteCitation)
    ```

    !\(other.noteCitation)
    [not a paper](https://example.org/\(other.id))
    [bad id](papertree://paper/invalid)
    \(source.noteCitation)
    """
  #expect(NoteBacklink.parse(example, source: source.id).isEmpty)
}

@Test func backlinksFollowEditsDeletionAndIndexReopening() throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let url = root.appendingPathComponent("search.sqlite")
  let source = Paper(), second = Paper(), target = Paper()
  let index = try SearchIndex(url: url)
  let link = "[Old custom label](papertree://paper/\(target.id.uuidString.lowercased()))"
  try index.update(source, notes: "First \(link)\n\nAgain \(link)")
  try index.update(second, notes: "Another \(link)")
  #expect(try index.backlinks(to: target.id).count == 3)
  try index.update(source, notes: "Only \(link)")
  try index.update(second, notes: "")
  let reopened = try SearchIndex(url: url)
  let results = try reopened.backlinks(to: target.id)
  #expect(results.count == 1)
  #expect(results.first?.source == source.id)
  #expect(results.first?.excerpt == "Only Old custom label")
  try reopened.update(source, notes: "Removed")
  #expect(try reopened.backlinks(to: target.id).isEmpty)
}
