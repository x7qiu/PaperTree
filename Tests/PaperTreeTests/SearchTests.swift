import Foundation
import Testing

@testable import PaperTreeCore

private func item(_ title: String) -> Paper {
  var p = Paper()
  p.title = title
  return p
}

@Test func namedPaperBeatsBodyReferencesAndNotes() throws {
  let idx = try SearchIndex(url: nil)
  let named = item("WireGuard")
  let mention = item("An Introduction to WireGuard")
  let notes = item("Comparison")
  let body = item("Measurements")
  let cited = item("History")
  for p in [named, mention, notes, body, cited] {
    try idx.update(p, notes: p.id == notes.id ? "Look into WireGuard tomorrow" : "")
  }
  try idx.indexPDF(
    body.id, stamp: "a",
    body: "First page\u{c}We measured " + String(repeating: "WireGuard ", count: 30), marks: [])
  try idx.indexPDF(cited.id, stamp: "b", body: "Text\n8. References\n[1] WireGuard", marks: [])
  let hits = try #require(try idx.search("wireguard"))
  #expect(
    hits.sorted { $0.value.score > $1.value.score }.map(\.key) == [
      named.id, mention.id, notes.id, body.id, cited.id,
    ])
  #expect(hits[body.id]?.source == "PDF · p. 2")
  #expect(hits[cited.id]?.source == "References · p. 1")
  #expect(hits[notes.id]?.excerpt == "Look into WireGuard tomorrow")
  #expect(hits[body.id]?.matched == "WireGuard")
  #expect(try idx.search("wireguard", scope: .titles)?.count == 2)
  #expect(try idx.search("wireguard", scope: .pdf)?.count == 2)
  #expect(try idx.search("wireguard", scope: .notes)?.count == 1)
}

@Test func searchNormalizesCompoundsAndTechnicalInitialisms() throws {
  let idx = try SearchIndex(url: nil)
  let wg = item("WireGuard: Next Generation Kernel Network Tunnel")
  let xdp = item(
    "The eXpress Data Path: Fast Programmable Packet Processing in the Operating System Kernel")
  let tls = item("The Design and Implementation of Datagram TLS")
  let hyphen = item("High-Speed Packet Processing")
  for p in [wg, xdp, tls, hyphen] { try idx.update(p, notes: "") }
  for q in [
    "wire", "GUARD", "wire guard", "wire-guard", "wirguard", "wiregauard", "WireGurad", "WireGusrd",
  ] {
    #expect(try idx.matches(q) == [wg.id])
  }
  #expect(try idx.matches("XDP") == [xdp.id])
  #expect(try idx.matches("DTLS") == [tls.id])
  #expect(try idx.matches("DXLS") == [])
  for q in ["high-speed", "high speed", "highspeed", "high‑speed"] {
    #expect(try idx.matches(q) == [hyphen.id])
  }
  #expect(try idx.matches("\"wirguard\"") == [])
  #expect(try idx.matches("\"wire\"") == [])
  #expect(try idx.matches("     ") == nil)
}

@Test func scopedTermsAndPhrasesRespectFieldAndPageBoundaries() throws {
  let idx = try SearchIndex(url: nil)
  var p = item("Network Analysis")
  p.authors = "Élodie García; Jason Donenfeld"
  p.year = "2023"
  p.tags = ["Packet Processing", "Transport"]
  p.venue = "NSDI"
  p.doi = "10.1001/example"
  p.abstract = "Layered systems"
  try idx.update(p, notes: "Check packet")
  try idx.indexPDF(
    p.id, stamp: "1", body: "Network\npacket\u{c}processing",
    marks: [Highlight(page: 2, text: "Verify algorithms")])
  #expect(
    try idx.matches("title:network author:garcia venue:NSDI year:2023 tag:\"packet processing\"")
      == [p.id])
  #expect(try idx.matches("title:analysis author:smith") == [])
  #expect(try idx.matches("author:network") == [])
  #expect(try idx.matches("year:202") == [])
  #expect(try idx.matches("10.1001/example") == [p.id])
  #expect(try idx.matches("packet network") == [p.id])
  #expect(try idx.matches("\"packet network\"") == [])
  #expect(try idx.matches("“network packet”") == [p.id])
  #expect(try idx.search("\"packet processing\"", scope: .pdf)?.isEmpty == true)
  #expect(try idx.search("layered", scope: .metadata)?.count == 1)
  #expect(try idx.search("verify", scope: .pdf)?.count == 0)
  #expect(try idx.search("verify", scope: .notes)?[p.id]?.source == "Highlight · p. 2")
  #expect(try idx.search("tag:transport title:network", scope: .pdf)?.count == 1)
  #expect(try idx.search("title:")?.isEmpty == true)
  for query in ["*", "\"", " OR ", "'; DROP TABLE entries;", "?", "-"] { _ = try idx.search(query) }
  #expect(try idx.matches("network") == [p.id])
}

@Test func indexRefreshAndReopenRemoveStalePassages() async throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let url = folder.appendingPathComponent("index.sqlite")
  var p = item("Earlier")
  let idx = try SearchIndex(url: url)
  try idx.update(p, notes: "archived")
  let reader = try SearchReader(url: url)
  try idx.indexPDF(p.id, stamp: "1", body: "original", marks: [Highlight(page: 1, text: "margin")])
  let first = try await reader.search("original", scope: .pdf, revision: idx.revision)
  #expect(first?.count == 1)
  try idx.indexPDF(p.id, stamp: "2", body: "replace-\nment", marks: [])
  p.title = "Later"
  try idx.update(p, notes: "current")
  let second = try await reader.search("replacement", scope: .pdf, revision: idx.revision)
  #expect(second?.count == 1)
  let reopened = try SearchIndex(url: url)
  for q in ["earlier", "archived", "original", "margin"] { #expect(try reopened.matches(q) == []) }
  #expect(try reopened.matches("later current replacement") == [p.id])
  try reopened.clearPDF(p.id)
  #expect(try reopened.matches("replacement") == [])
  #expect(try reopened.matches("later current") == [p.id])
}

@Test func smartSearchScopeIsBackwardCompatible() throws {
  let old = #"{"query":"systems","tags":"","venue":"","from":"","to":""}"#
  var filter = try JSONDecoder().decode(Filter.self, from: Data(old.utf8))
  #expect(filter.scope == .everything)
  filter.scope = .notes
  let saved = try JSONEncoder().encode(filter)
  #expect(try JSONDecoder().decode(Filter.self, from: saved).scope == .notes)
  filter.scope = .everything
  #expect(
    !String(decoding: try JSONEncoder().encode(filter), as: UTF8.self).contains("searchScope"))
}

@Test func exactAndLeadingTitlesBeatScatteredWords() throws {
  let idx = try SearchIndex(url: nil)
  let order = [
    "Packet Processing", "Packet Processing in Linux", "A Survey of Packet Processing",
    "Processing a Packet",
  ]
  let papers = order.map(item)
  for p in papers { try idx.update(p, notes: "") }
  let matches = try #require(try idx.search("packet processing"))
  #expect(matches[papers[0].id]!.score > matches[papers[1].id]!.score)
  #expect(matches[papers[1].id]!.score > matches[papers[2].id]!.score)
  #expect(try idx.matches("\"packet processing\"") == Set(papers.prefix(3).map(\.id)))
}
