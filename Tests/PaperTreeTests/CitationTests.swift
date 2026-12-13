import Foundation
import Testing

@testable import PaperTreeCore

private let exampleWork = #"""
  {"id":"https://openalex.org/W123","title":"River systems","doi":"https://doi.org/10.1234/River","publication_year":2020,"cited_by_count":96,"referenced_works_count":7,"fwci":1.28,"authorships":[{"author":{"display_name":"A. Brook"}}],"primary_location":{"source":{"display_name":"Hydrology"}}}
  """#
private let otherWork = #"""
  {"id":"https://openalex.org/W321","title":"Floodplains","doi":null,"cited_by_count":0,"referenced_works_count":0,"fwci":null}
  """#

@Test func citationDOIsAndIdentifiers() async throws {
  var paper = Paper()
  #expect(paper.citationDOI == nil)
  paper.arxiv = "arXiv:2001.12345v3"
  #expect(paper.citationDOI == "10.48550/arxiv.2001.12345")
  paper.doi = "https://doi.org/10.1234/River"
  #expect(paper.citationDOI == "10.1234/river")
  let service = OpenAlex { url in
    #expect(url.host == "api.openalex.org")
    #expect(url.path.hasSuffix("10.1234/river"))
    return Data(exampleWork.utf8)
  }
  let work = try await service.lookup(paper.doi)
  #expect(work.id == "W123")
  #expect(work.doi == paper.citationDOI)
  #expect(work.count == 96 && work.referenceCount == 7)
  #expect(work.subtitle == "A. Brook · 2020 · Hydrology")
  #expect(work.fwci == 1.28)
  await #expect(throws: Issue.self) { _ = try await service.lookup("unrelated string") }
}

@Test func outgoingAndIncomingAreNotReversed() async throws {
  let service = OpenAlex { url in
    if url.path.hasSuffix("W123") { return Data(exampleWork.utf8) }
    let params = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
    let query = Dictionary(uniqueKeysWithValues: params.map { ($0.name, $0.value ?? "") })
    #expect(query["sort"] == "cited_by_count:desc")
    let matches: String
    switch (query["filter"], query["page"]) {
    case ("cited_by:W123", "1"): matches = otherWork
    case ("cites:W123", "1"): matches = exampleWork
    case ("cites:W123", "2"): matches = exampleWork + "," + otherWork
    default: throw Issue("Unexpected direction or offset")
    }
    return Data("{\"meta\":{\"count\":87},\"results\":[\(matches)]}".utf8)
  }
  let work = try await service.lookup("W123")
  let outgoing = try await service.list(.references, for: work)
  let incoming = try await service.list(.citing, for: work)
  #expect(outgoing.works.map(\.id) == ["W321"])
  #expect(incoming.works.map(\.id) == ["W123"])
  #expect(incoming.total == 87 && incoming.hasMore)
  let more = try await service.list(.citing, for: work, page: 2)
  let combined = incoming.appending(more)
  #expect(combined.works.map(\.id) == ["W123", "W321"])
  #expect(!combined.hasMore && combined.updated == incoming.updated)
}

@Test func citationCacheSurvivesRefreshAndRejectsStaleMatches() async throws {
  var p = Paper()
  p.title = "River systems"
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let cache = CitationCache(folder: folder)
  let api = OpenAlex { url in Data((url.path.hasSuffix("W321") ? otherWork : exampleWork).utf8) }
  let first = try await api.lookup("W123")
  let other = try await api.lookup("W321")
  var original = CitationSnapshot(paper: p, work: first)
  original[.references] = CitationPage(total: 1, number: 1, works: [other], updated: Date())
  try cache.save(original, for: p)
  let offline = OpenAlex { _ in throw URLError(.notConnectedToInternet) }
  await #expect(throws: URLError.self) { _ = try await offline.lookup("W123") }
  #expect(CitationCache(folder: folder).load(for: p) == original)
  let updated = CitationSnapshot(paper: p, work: first, previous: original)
  #expect(updated.references == original.references)
  let relinked = CitationSnapshot(paper: p, work: other, previous: original)
  #expect(relinked.references == nil && relinked.work.count == 0)
  p.tags = ["new tag"]
  p.favorite = true
  #expect(cache.load(for: p) == original)
  p.doi = "10.8888/changed"
  #expect(cache.load(for: p) == nil)
  #expect(throws: Issue.self) { try cache.save(original, for: p) }
}

@Test func batchMatchesByIdentifierAndSkipsMissingWorks() async throws {
  let api = OpenAlex { url in
    #expect(url.host == "api.openalex.org")
    return Data("{\"meta\":{\"count\":2},\"results\":[\(otherWork),\(exampleWork)]}".utf8)
  }
  let byDOI = try await api.batch(["10.1234/missing", "10.1234/river"], byID: false)
  #expect(byDOI["10.1234/river"]?.count == 96 && byDOI["10.1234/missing"] == nil)
  let byID = try await api.batch(["W123", "W321"], byID: true)
  #expect(byID["W321"]?.count == 0 && byID["W123"]?.count == 96)
}

@Test func titleSearchReturnsReviewableMatches() async throws {
  let api = OpenAlex { url in
    #expect(url.host == "api.crossref.org")
    #expect(
      URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value
        == "River & sea")
    return Data(
      #"{"message":{"items":[{"DOI":"10.1234/test","title":["River & sea"],"issued":{"date-parts":[[2023]]},"author":[{"family":"Brook"}]},{}]}}"#
        .utf8)
  }
  let matches = try await api.find(title: "River & sea")
  #expect(
    matches.count == 1 && matches.first?.id == "10.1234/test"
      && matches.first?.subtitle == "Brook · 2023")
}
