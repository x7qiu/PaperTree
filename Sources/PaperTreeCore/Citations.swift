import Foundation

extension Paper {
  /// Only valid identifiers are eligible for library-wide requests.
  package var citationDOI: String? {
    if let value = doi.clean.lowercased().match(
      #"^(?:https?://(?:dx\.)?doi\.org/|doi:\s*)?(10\.\d{4,9}/[^\s]+)$"#, group: 1)
    {
      return value
    }
    if let base = arxiv.clean.lowercased().match(
      #"^(?:arxiv:\s*)?([0-9]{4}\.[0-9]{4,5}|[a-z.-]+/\d{7})(?:v\d+)?$"#, group: 1)
    {
      return "10.48550/arxiv." + base
    }
    return nil
  }

  package var citationFingerprint: String {
    digest(Data([doi, arxiv, title].joined(separator: "\n").utf8))
  }
}

package enum CitationDirection: String, CaseIterable, Codable {
  case references = "References"
  case citing = "Cited by"
  // OpenAlex's filter describes the returned works, not the selected paper.
  var filter: String { self == .references ? "cited_by" : "cites" }
}

package struct CitationWork: Codable, Identifiable, Equatable {
  package let id: String
  package let doi: String?
  package let title: String
  package let author: String?
  package let year: Int?
  package let venue: String?
  package let count: Int
  package let referenceCount: Int
  package let fwci: Double?
  package var url: URL { URL(string: "https://openalex.org")!.appendingPathComponent(id) }
  package var subtitle: String {
    [author, year.map(String.init), venue].compactMap { $0 }.filter { !$0.isEmpty }.joined(
      separator: " · ")
  }
}

package struct CitationPage: Codable, Equatable {
  package let total: Int
  package let number: Int
  package let works: [CitationWork]
  package let updated: Date
  package var hasMore: Bool { number * OpenAlex.pageSize < min(total, 10_000) && !works.isEmpty }

  package func appending(_ page: CitationPage) -> CitationPage {
    var ids = Set(works.map(\.id))
    return CitationPage(
      total: page.total, number: page.number,
      works: works + page.works.filter { ids.insert($0.id).inserted }, updated: updated)
  }
}

package struct CitationSnapshot: Codable, Equatable {
  package let fingerprint: String
  package let work: CitationWork
  package let updated: Date
  package var references: CitationPage?
  package var citing: CitationPage?

  package init(paper: Paper, work: CitationWork, previous: CitationSnapshot? = nil) {
    self.fingerprint = paper.citationFingerprint
    self.work = work
    updated = Date()
    if let previous, previous.work.id == work.id, previous.fingerprint == fingerprint {
      references = previous.references
      citing = previous.citing
    }
  }
  package subscript(_ direction: CitationDirection) -> CitationPage? {
    get { direction == .references ? references : citing }
    set { if direction == .references { references = newValue } else { citing = newValue } }
  }

  package func matches(_ p: Paper) -> Bool { fingerprint == p.citationFingerprint }
}

package struct CitationCache {
  let folder: URL
  package init(folder: URL) { self.folder = folder }
  private func file(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".json") }
  package func load(for paper: Paper) -> CitationSnapshot? {
    guard let data = try? Data(contentsOf: file(paper.id)),
      let value = try? JSONDecoder().decode(CitationSnapshot.self, from: data), value.matches(paper)
    else { return nil }
    return value
  }
  package func save(_ entry: CitationSnapshot, for paper: Paper) throws {
    guard entry.matches(paper) else { throw Issue("The paper changed. Refresh again.") }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try JSONEncoder().encode(entry).write(to: file(paper.id), options: .atomic)
  }
}

package struct TitleMatch: Identifiable {
  package let id: String
  package let title: String
  package let subtitle: String
}

package struct OpenAlex {
  static let pageSize = 50
  private let load: (URL) async throws -> Data
  package init() { self.load = Self.fetch }
  init(load: @escaping (URL) async throws -> Data) { self.load = load }

  private static func fetch(_ url: URL) async throws -> Data {
    try Task.checkCancellation()
    var request = URLRequest(
      url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
    request.setValue(
      "PaperTree/1.2 (https://github.com/x7qiu/PaperTree)", forHTTPHeaderField: "User-Agent")
    let (data, response) = try await URLSession.shared.data(for: request)
    let service = url.host == "api.crossref.org" ? "Crossref" : "OpenAlex"
    switch (response as? HTTPURLResponse)?.statusCode {
    case 200: return data
    case 404: throw Issue("No match in \(service). Check the identifier or search by title.")
    case 429: throw Issue("\(service) is rate-limiting requests. Please try later.")
    default: throw Issue("\(service) could not complete the request. Please try again later.")
    }
  }

  private struct Work: Decodable {
    struct Authorship: Decodable {
      struct Author: Decodable { let display_name: String? }
      let author: Author?
    }
    struct Location: Decodable {
      struct Source: Decodable { let display_name: String? }
      let source: Source?
    }
    let id: String
    let title: String?
    let doi: String?
    let publication_year: Int?
    let authorships: [Authorship]?
    let primary_location: Location?
    let cited_by_count: Int
    let referenced_works_count: Int
    let fwci: Double?
    var value: CitationWork {
      get throws {
        guard let key = id.match(#"(?i)^(?:https://openalex.org/)?(W\d+)$"#, group: 1) else {
          throw Issue("Invalid OpenAlex work identifier.")
        }
        return CitationWork(
          id: key.uppercased(),
          doi: doi?.lowercased().replacingOccurrences(of: "https://doi.org/", with: ""),
          title: title?.clean ?? "Untitled work",
          author: authorships?.first?.author?.display_name, year: publication_year,
          venue: primary_location?.source?.display_name,
          count: cited_by_count, referenceCount: referenced_works_count, fwci: fwci)
      }
    }
  }
  private struct Results: Decodable {
    struct Meta: Decodable { let count: Int }
    let meta: Meta
    let results: [Work]
  }
  private let fields =
    "id,doi,title,publication_year,cited_by_count,referenced_works_count,fwci,authorships,primary_location"

  private func request(path: String = "", query: [String: String] = [:]) async throws -> Data {
    var url = URLComponents(string: "https://api.openalex.org/works")!
    url.path += path
    url.queryItems =
      query.map { URLQueryItem(name: $0.key, value: $0.value) } + [
        URLQueryItem(name: "select", value: fields)
      ]
    url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    guard let target = url.url else { throw Issue("Invalid citation request.") }
    return try await load(target)
  }

  package func lookup(_ identifier: String) async throws -> CitationWork {
    let key = identifier.clean
    let path: String
    if let id = key.match(#"(?i)^(?:https://openalex.org/)?(W\d+)$"#, group: 1) {
      path = id.uppercased()
    } else {
      var p = Paper()
      p.doi = key
      p.arxiv = key
      guard let doi = p.citationDOI else {
        throw Issue("Enter a DOI, arXiv ID, or OpenAlex work ID.")
      }
      path = "https://doi.org/" + doi
    }
    let data = try await request(path: "/" + path)
    return try JSONDecoder().decode(Work.self, from: data).value
  }

  package func list(_ direction: CitationDirection, for work: CitationWork, page: Int = 1)
    async throws -> CitationPage
  {
    guard (1...10_000 / Self.pageSize).contains(page) else {
      throw Issue("Open the work on OpenAlex to browse more results.")
    }
    let query = [
      "filter": "\(direction.filter):\(work.id)", "sort": "cited_by_count:desc",
      "per_page": String(Self.pageSize), "page": String(page),
    ]
    let data = try await request(query: query)
    let result = try JSONDecoder().decode(Results.self, from: data)
    var seen = Set<String>()
    let works = try result.results.map { try $0.value }.filter { seen.insert($0.id).inserted }
    return CitationPage(total: result.meta.count, number: page, works: works, updated: Date())
  }

  /// One request per group, with the response matched by ID rather than position.
  package func batch(_ keys: [String], byID: Bool) async throws -> [String: CitationWork] {
    guard !keys.isEmpty else { return [:] }
    guard keys.count <= 25, keys.allSatisfy({ !$0.contains("|") && !$0.contains(",") }) else {
      throw Issue("Unsupported identifier in batch. Refresh that paper separately.")
    }
    let query = [
      "filter": (byID ? "openalex:" : "doi:") + keys.joined(separator: "|"), "per_page": "100",
    ]
    let data = try await request(query: query)
    let result = try JSONDecoder().decode(Results.self, from: data)
    var records = [String: CitationWork]()
    for row in result.results {
      let work = try row.value
      if let key = byID ? work.id : work.doi, keys.contains(key) { records[key] = work }
    }
    return records
  }

  package func find(title: String) async throws -> [TitleMatch] {
    var url = URLComponents(string: "https://api.crossref.org/works")!
    url.queryItems = [
      URLQueryItem(name: "query.title", value: title.clean), URLQueryItem(name: "rows", value: "6"),
      URLQueryItem(name: "select", value: "DOI,title,author,issued,container-title"),
    ]
    url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    guard let target = url.url else { throw Issue("Invalid title.") }
    let data = try await load(target)
    typealias Object = [String: Any]
    guard let root = try JSONSerialization.jsonObject(with: data) as? Object,
      let items = (root["message"] as? Object)?["items"] as? [Object]
    else { throw Issue("Invalid Crossref response.") }
    var seen = Set<String>()
    return items.compactMap { item in
      guard let doi = item["DOI"] as? String, let title = (item["title"] as? [String])?.first,
        seen.insert(doi.lowercased()).inserted
      else { return nil }
      let author = (item["author"] as? [Object])?.first?["family"] as? String
      let year = ((item["issued"] as? Object)?["date-parts"] as? [[Int]])?.first?.first
      let venue = (item["container-title"] as? [String])?.first
      return TitleMatch(
        id: doi, title: title,
        subtitle: [author, year.map(String.init), venue].compactMap { $0 }.joined(separator: " · "))
    }
  }
}
