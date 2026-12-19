import Testing

@testable import PaperTreeCore

private func venues(_ names: [String]) -> [Paper] {
  names.map { name in
    var paper = Paper()
    paper.venue = name
    return paper
  }
}

@Test func venueSuggestionsUseOtherActivePapersAfterTwoCharacters() {
  var papers = venues(["SIGMOD", "SIGGRAPH", "  SIGCOMM  ", "", "NSDI"])
  papers[1].trashed = true
  let all = Dictionary(uniqueKeysWithValues: papers.map { ($0.id, $0) })
  func suggestions(_ term: String) -> [String] {
    venueSuggestions(for: term, in: all, excluding: papers[0].id)
  }
  #expect(suggestions(" s ") == [])
  #expect(suggestions("si") == ["SIGCOMM"])
  #expect(suggestions("comm") == ["SIGCOMM"])
  #expect(suggestions("sigcomm") == ["SIGCOMM"])
  #expect(suggestions("SIGCOMM") == [])
  #expect(suggestions("unlisted") == [])
}

@Test func venueMatchesRankPrefixesBeforeFrequencyAndDeduplicateSpelling() {
  let papers = venues([
    "", "ACM SIGCOMM", "ACM SIGCOMM", "SIGMOD", "Sigmod", "SIGMOD", "SIGIR", "SIGCOMM",
  ])
  let all = Dictionary(uniqueKeysWithValues: papers.map { ($0.id, $0) })
  #expect(
    venueSuggestions(for: "sig", in: all, excluding: papers[0].id) == [
      "SIGMOD", "SIGCOMM", "SIGIR", "ACM SIGCOMM",
    ])
}

@Test func venueSuggestionsKeepFullNamesAndLimitResults() {
  let papers = venues(
    ["", "IEEE Transactions on Computers, Systems and Software"] + (1...9).map { "Venue \($0)" })
  let all = Dictionary(uniqueKeysWithValues: papers.map { ($0.id, $0) })
  #expect(venueSuggestions(for: "on comp", in: all, excluding: papers[0].id) == [papers[1].venue])
  #expect(venueSuggestions(for: "ve", in: all, excluding: papers[0].id).count == 6)
}
