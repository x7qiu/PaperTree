import Foundation
import Testing

@testable import PaperTreeCore

private func entry(_ venue: String, _ year: String = "", tags: [String] = [], trash: Bool = false)
  -> Paper
{
  var paper = Paper()
  paper.venue = venue
  paper.year = year
  paper.tags = tags
  paper.trashed = trash
  return paper
}

private func overview(_ papers: [Paper], catalog: Catalog = Catalog()) -> LibraryOverview {
  LibraryOverview(
    papers: Dictionary(uniqueKeysWithValues: papers.map { ($0.id, $0) }), catalog: catalog)
}

@Test func automaticVenuesRequireAnEntireKnownName() {
  for (input, expected) in [
    ("SIGCOMM", "SIGCOMM"), ("acm  sigcomm", "SIGCOMM"), ("SIGCOMM ’25", "SIGCOMM"),
    ("Proceedings of the 2025 ACM SIGCOMM Conference", "SIGCOMM"),
    ("ACM Special Interest Group on Data Communication", "SIGCOMM"),
    ("Proceedings of the 2024 ACM Internet Measurement Conference (IMC ’24)", "IMC"),
    ("22nd USENIX Symposium on Networked Systems Design and Implementation (NSDI 25)", "NSDI"),
    ("USENIX Security Symposium (USENIX Security 24)", "USENIX Security"),
    ("IEEE Symposium on Security & Privacy", "IEEE S&P"),
    (
      "Proceedings of the 2024 ACM SIGSAC Conference on Computer and Communications Security", "CCS"
    ),
    ("ACM SIGCOMM Computer Communication Review", "ACM SIGCOMM Computer Communication Review"),
    ("Workshop on Internet Measurement Conference", "Workshop on Internet Measurement Conference"),
    ("An unfamiliar journal 2025", "An unfamiliar journal 2025"),
    ("", ""),
  ] {
    #expect(VenueNames.automatic(input) == expected)
  }
}

@Test func groupedVenuesIncludeEachActivePaperAndYearsAreExact() throws {
  let papers = [
    entry("ACM SIGCOMM", "2025"), entry("SIGCOMM", "2024"), entry("SIGCOMM '25", " 2025 "),
    entry("SIGCOMM"), entry("SIGCOMM", "2023", trash: true), entry("", "2025"),
    entry("SIGCOMM Workshop", "2025"),
  ]
  let info = overview(papers)
  #expect(info.activeCount == 6)
  #expect(info.venues.map(\.label) == ["SIGCOMM", "SIGCOMM Workshop", "No venue"])
  let group = try #require(info.venues.first)
  #expect(group.count == 4)
  #expect(group.years == ["2025", "2024", ""])
  #expect(group.yearCounts == ["2025": 2, "2024": 1, "": 1])
  #expect(papers.filter { info.matches($0, venue: group.id, year: "2025") }.count == 2)
  #expect(papers.filter { info.matches($0, venue: group.id, year: nil) }.count == 4)
  #expect(info.matches(papers[3], venue: group.id, year: ""))
  #expect(info.matches(papers[5], venue: "", year: "2025"))
  #expect(info.venue(for: papers[0]) == "SIGCOMM")
}

@Test func tagTotalsCountDistinctDescendantsAndFollowMoves() {
  var catalog = Catalog()
  catalog.placeTag("Methods", under: "Topics")
  catalog.placeTag("Routing", under: "Methods")
  catalog.placeTag("Mapping", under: "Methods")
  let a = entry("IMC", tags: ["routing", "Mapping", "Methods", "Routing"])
  let b = entry("IMC", tags: ["MAPPING"])
  let c = entry("IMC", tags: ["Topics"])
  let d = entry("", tags: ["   "])
  let papers = [
    a, b, c, d, entry("", tags: [], trash: true), entry("", tags: ["Routing"], trash: true),
  ]
  var info = overview(papers, catalog: catalog)
  #expect(info.tagMembers["topics"] == [a.id, b.id, c.id])
  #expect(info.tagMembers["methods"] == [a.id, b.id])
  #expect(info.tagMembers["routing"] == [a.id])
  #expect(info.untagged == [d.id])
  catalog.placeTag("Mapping", under: nil)
  info = overview(papers, catalog: catalog)
  #expect(info.tagMembers["topics"] == [a.id, c.id])
  #expect(info.tagMembers["mapping"] == [a.id, b.id])
  var tagged = d
  tagged.tags = ["Mapping"]
  #expect(overview([tagged], catalog: catalog).untagged.isEmpty)
}

@Test func venueOverridesRoundTripWithoutChangingCitationsOrOldLibraries() throws {
  let old = #"{"folders":[],"colors":{},"template":"","naming":"{title}","lookup":false}"#
  var catalog = try JSONDecoder().decode(Catalog.self, from: Data(old.utf8))
  #expect(catalog.venueAliases == nil)
  let p = entry("ACM SIGCOMM", "2026")
  let original = BibTeX.export(p)
  catalog.setVenueName(p.venue, display: "My Conference")
  let restored = try JSONDecoder().decode(Catalog.self, from: JSONEncoder().encode(catalog))
  let info = overview([p, entry("My Conference")], catalog: restored)
  #expect(info.venues.count == 1)
  #expect(info.venue(for: p) == "My Conference")
  #expect(BibTeX.export(p) == original && original.contains("ACM SIGCOMM"))
  catalog.setVenueName(p.venue, display: p.venue)
  #expect(catalog.venueName(p.venue) == "ACM SIGCOMM")
  catalog.setVenueName(p.venue, display: "SIGCOMM")
  #expect(catalog.venueAliases == nil)
}

@Test func filtersAndSearchSeeBothVenueNamesAndForgetOldOverrides() throws {
  var rule = Filter()
  let p = entry("Internet Measurement Conference")
  let index = try SearchIndex(url: nil)
  let display = Catalog().venueName(p.venue)
  try index.update(p, notes: "", displayVenue: display)
  for name in ["IMC", "Measurement"] {
    rule.venue = name
    #expect(rule.includes(p, matching: nil, displayVenue: display))
    #expect(try index.matches("venue:" + name) == [p.id])
  }
  try index.update(p, notes: "", displayVenue: "Fieldwork")
  #expect(try index.matches("venue:IMC") == [])
  #expect(try index.matches("venue:Fieldwork") == [p.id])
  #expect(try index.matches("venue:Measurement") == [p.id])
}
