import Foundation

package enum BibTeX {
  package static func export(_ paper: Paper) -> String {
    let kind = paper.publicationType ?? (paper.venue.isEmpty ? "misc" : "inproceedings")
    let fields = [
      ("title", paper.title),
      (
        "author", paper.authors.components(separatedBy: ";").map(\.clean).joined(separator: " and ")
      ), ("year", paper.year), (kind == "article" ? "journal" : "booktitle", paper.venue),
      ("doi", paper.doi), ("eprint", paper.arxiv), ("abstract", paper.abstract),
      ("keywords", paper.tags.tagInput),
    ]
    let body = fields.filter { !$0.1.isEmpty }.map { key, value in
      let escaped = value.replacingOccurrences(of: "&", with: "\\&").replacingOccurrences(
        of: "%", with: "\\%")
      return "  \(key) = {\(escaped)}"
    }.joined(separator: ",\n")
    return "@\(kind){\(paper.key),\n\(body)\n}\n"
  }
  /// Scan delimited values including nested braces, escaped characters and bare years.
  package static func parse(_ source: String) -> [Paper] {
    var result = [Paper]()
    let input = Array(source)
    var i = 0
    func take(until stops: String) -> String {
      let start = i
      while i < input.count && !stops.contains(input[i]) { i += 1 }
      return String(input[start..<i]).clean
    }
    func spaces() { while i < input.count && (input[i].isWhitespace || input[i] == ",") { i += 1 } }
    func value() -> String {
      guard i < input.count, input[i] == "{" || input[i] == "\"" else { return take(until: ",})") }
      let delimiter: Character = input[i] == "{" ? "}" : "\""
      i += 1
      var depth = 0
      var text = ""
      while i < input.count {
        let ch = input[i]
        i += 1
        if ch == delimiter && depth == 0 { break }
        if ch == "\\", i < input.count {
          if !"&%".contains(input[i]) { text.append(ch) }
          text.append(input[i])
          i += 1
          continue
        }
        if ch == "{" { depth += 1 }
        if ch == "}" { depth -= 1 }
        text.append(ch)
      }
      return text.clean
    }
    while i < input.count {
      _ = take(until: "@")
      i += 1
      if i >= input.count { break }
      let type = take(until: "{(").canonical
      if i >= input.count { break }
      i += 1
      if ["string", "preamble", "comment"].contains(type) { continue }
      var p = Paper()
      p.publicationType = type.match(#"^[a-z]+$"#)
      p.key = take(until: ",})")
      var fields = [String: String]()
      while i < input.count {
        spaces()
        let key = take(until: "=})").canonical
        guard i < input.count, input[i] == "=" else { break }
        i += 1
        spaces()
        fields[key] = value()
      }
      p.title = fields["title"] ?? ""
      if p.title.isEmpty { continue }
      p.authors = (fields["author"] ?? "").replacingOccurrences(
        of: #"(?i)\s+and\s+"#, with: "; ", options: .regularExpression)
      p.venue = fields["booktitle"] ?? fields["journal"] ?? ""
      p.year = fields["year"] ?? ""
      p.doi = fields["doi"] ?? ""
      p.abstract = fields["abstract"] ?? ""
      p.tags = fields["keywords"]?.tagList ?? []
      p.arxiv = fields["eprint"] ?? ""
      result.append(p)
    }
    return result
  }
}

package enum Metadata {
  package static func identifiers(_ text: String) -> (String, String) {
    let doi =
      text.match(#"(?i)\b10\.\d{4,9}/[-._;()/:A-Z0-9]+"#)?.trimmingCharacters(
        in: CharacterSet(charactersIn: ".,;")) ?? ""
    let arxiv =
      text.match(#"(?i)arxiv(?:\s*:\s*|\.org/(?:abs|pdf)/)(\d{4}\.\d{4,5})"#, group: 1) ?? ""
    return (doi, arxiv)
  }
  package static func fetch(_ paper: Paper) async throws -> Paper {
    let arxiv = paper.arxiv.clean
    var url: URL
    if !paper.doi.clean.isEmpty {
      let doi = identifiers(paper.doi).0
      guard !doi.isEmpty else { throw Issue("Enter a valid DOI.") }
      url = URL(string: "https://api.crossref.org/works/")!.appendingPathComponent(doi)
    } else {
      guard arxiv.match(#"^\d{4}\.\d{4,5}(v\d+)?$"#) != nil else {
        throw Issue("Enter a DOI or arXiv ID.")
      }
      url = URL(string: "https://export.arxiv.org/api/query?id_list=" + arxiv)!
    }
    var request = URLRequest(url: url, timeoutInterval: 12)
    request.setValue("PaperTree/1.0 (macOS research library)", forHTTPHeaderField: "User-Agent")
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw Issue("Metadata unavailable. Check your identifier or try later.")
    }
    return try paper.doi.clean.isEmpty ? atom(data) : crossref(data)
  }
  package static func crossref(_ data: Data) throws -> Paper {
    typealias Object = [String: Any]
    guard let json = try JSONSerialization.jsonObject(with: data) as? Object,
      let m = json["message"] as? Object, let title = (m["title"] as? [String])?.first
    else { throw Issue("Missing Crossref title.") }
    var p = Paper()
    p.title = title
    p.doi = m["DOI"] as? String ?? ""
    p.publicationType = (m["type"] as? String) == "journal-article" ? "article" : "inproceedings"
    p.venue =
      (m["event"] as? Object)?["name"] as? String ?? (m["container-title"] as? [String])?.first
      ?? ""
    p.abstract = (m["abstract"] as? String ?? "").replacingOccurrences(
      of: "<[^>]*>", with: "", options: .regularExpression)
    p.authors = (m["author"] as? [Object] ?? []).map { a in
      a["name"] as? String
        ?? ["given", "family"].compactMap { a[$0] as? String }.joined(separator: " ")
    }.joined(separator: "; ")
    for key in ["published-print", "published", "issued"] {
      if let year = ((m[key] as? Object)?["date-parts"] as? [[Int]])?.first?.first {
        p.year = String(year)
        break
      }
    }
    return p
  }
  package static func atom(_ data: Data) throws -> Paper {
    let doc = try XMLDocument(data: data, options: .nodeLoadExternalEntitiesNever)
    guard let entry = try doc.nodes(forXPath: "//*[local-name()='entry']").first else {
      throw Issue("Missing arXiv entry.")
    }
    func values(_ field: String) -> [String] {
      ((try? entry.nodes(forXPath: ".//*[local-name()='\(field)']")) ?? []).compactMap {
        $0.stringValue?.split(whereSeparator: \.isWhitespace).joined(separator: " ")
      }
    }
    var p = Paper()
    p.publicationType = "misc"
    p.title = values("title").first ?? ""
    guard !p.title.isEmpty, p.title != "Error" else { throw Issue("Invalid arXiv record.") }
    p.authors = values("name").joined(separator: "; ")
    p.year = String((values("published").first ?? "").prefix(4))
    p.abstract = values("summary").first ?? ""
    p.venue = values("journal_ref").first ?? "arXiv"
    p.doi = values("doi").first ?? ""
    return p
  }
}
