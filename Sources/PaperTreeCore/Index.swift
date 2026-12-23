import CSQLite
import Foundation

package final class SearchIndex {
  private var db: OpaquePointer?
  package private(set) var revision = 0
  fileprivate var vocabulary: Set<String>?

  package init(url: URL?) throws {
    if let url {
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }
    guard sqlite3_open(url?.path ?? ":memory:", &db) == SQLITE_OK else {
      throw Issue("Cannot open the local search index.")
    }
    if url != nil { try run("PRAGMA journal_mode=WAL") }
    // Only derived data lives here. Older versions combined all fields and
    // discarded page boundaries. Rebuild those rows from the portable library.
    try run(
      "CREATE TABLE IF NOT EXISTS entries(id TEXT PRIMARY KEY, signature TEXT, names TEXT, notes TEXT, stamp TEXT DEFAULT '', marks TEXT DEFAULT '[]', preview TEXT DEFAULT '')"
    )
    try run(
      "CREATE VIRTUAL TABLE IF NOT EXISTS passages USING fts5(text, aliases, owner, kind UNINDEXED, page UNINDEXED, tokenize='unicode61 remove_diacritics 2')"
    )
    try run("CREATE VIRTUAL TABLE IF NOT EXISTS terms USING fts5vocab(passages, 'row')")
    try run(
      """
      CREATE TABLE IF NOT EXISTS note_links(
        source TEXT, target TEXT, block INTEGER, firstLine INTEGER, lastLine INTEGER,
        heading TEXT, excerpt TEXT, PRIMARY KEY(source,target,block))
      """)
    try run("CREATE INDEX IF NOT EXISTS note_links_target ON note_links(target)")
    try run("DROP TABLE IF EXISTS documents")
  }
  fileprivate init(reader url: URL) throws {
    guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
      throw Issue("Cannot read the local search index.")
    }
    sqlite3_progress_handler(db, 1000, { _ in Task.isCancelled ? 1 : 0 }, nil)
  }

  deinit { sqlite3_close(db) }
  private func run(_ sql: String, _ values: [String] = [], row: ([String]) -> Void = { _ in })
    throws
  {
    var stmt: OpaquePointer?
    func failure() -> Issue { Issue(String(cString: sqlite3_errmsg(db))) }
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw failure() }
    defer { sqlite3_finalize(stmt) }
    for (i, s) in values.enumerated() {
      guard
        sqlite3_bind_text(
          stmt, Int32(i + 1), s, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
          == SQLITE_OK
      else { throw failure() }
    }
    while true {
      switch sqlite3_step(stmt) {
      case SQLITE_ROW:
        row(
          (0..<sqlite3_column_count(stmt)).map { i in
            sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? ""
          })
      case SQLITE_DONE: return
      default: throw failure()
      }
    }
  }
  private func transaction(_ body: () throws -> Void) throws {
    try run("BEGIN IMMEDIATE")
    do {
      try body()
      try run("COMMIT")
      revision += 1
    } catch {
      try? run("ROLLBACK")
      throw error
    }
  }

  private func add(_ id: UUID, _ field: SearchField, _ text: String, page: Int? = nil) throws {
    guard !text.isEmpty else { return }
    try run(
      "INSERT INTO passages VALUES (?,?,?,?,?)",
      [
        text, SearchTerm.aliases(text, title: field == .title), id.uuidString, field.rawValue,
        page.map(String.init) ?? "",
      ])
  }

  private func remove(_ id: UUID, pdf: Bool) throws {
    // Use the indexed owner column to avoid scanning every PDF on each edit.
    try run(
      "DELETE FROM passages WHERE passages MATCH ? AND (page != '') = CAST(? AS INTEGER)",
      [
        "owner : \"\(id.uuidString)\"", pdf ? "1" : "0",
      ])
  }

  package func update(_ p: Paper, notes: String, displayVenue: String? = nil) throws {
    var fields: [(SearchField, String)] =
      [
        (.title, p.title), (.author, p.authors), (.year, p.year), (.venue, p.venue),
        (.identifier, p.doi), (.identifier, p.arxiv), (.identifier, p.key), (.abstract, p.abstract),
      ] + p.displayTags.map { (.tag, $0) }
    if let displayVenue, displayVenue.canonical != p.venue.canonical {
      fields.append((.venue, displayVenue))
    }
    // Reindex existing linked notes once, even when the source text is unchanged.
    let linkVersion = notes.localizedCaseInsensitiveContains("papertree://paper/") ? "links1:" : ""
    let signature = linkVersion + digest(
      try JSONEncoder().encode(fields.map { [$0.0.rawValue, $0.1] } + [["notes", notes]]))
    var current = false
    try run("SELECT signature FROM entries WHERE id=?", [p.id.uuidString]) {
      current = $0[0] == signature
    }
    guard !current else { return }
    let names = [p.title, p.authors, p.tagText].joined(separator: " ")
    try transaction {
      try run(
        """
        INSERT INTO entries(id,signature,names,notes) VALUES (?,?,?,?)
        ON CONFLICT(id) DO UPDATE SET signature=excluded.signature,names=excluded.names,notes=excluded.notes
        """, [p.id.uuidString, signature, names, notes])
      try remove(p.id, pdf: false)
      for (field, value) in fields { try add(p.id, field, value) }
      try add(p.id, .notes, notes)
      try run("DELETE FROM note_links WHERE source=?", [p.id.uuidString])
      for link in NoteBacklink.parse(notes, source: p.id) {
        try run(
          """
          INSERT INTO note_links(source,target,block,firstLine,lastLine,heading,excerpt)
          VALUES (?,?,?,?,?,?,?)
          """,
          [p.id.uuidString, link.target.uuidString, String(link.block), String(link.firstLine),
           String(link.lastLine), link.heading, link.excerpt])
      }
    }
    vocabulary = nil
  }

  package func backlinks(to target: UUID) throws -> [NoteBacklink] {
    var links = [NoteBacklink]()
    try run(
      """
      SELECT source,block,firstLine,lastLine,heading,excerpt FROM note_links
      WHERE target=? ORDER BY source,firstLine,block
      """, [target.uuidString]
    ) { row in
      guard let source = UUID(uuidString: row[0]), let block = Int(row[1]),
        let start = Int(row[2]), let end = Int(row[3]) else { return }
      links.append(NoteBacklink(source: source, target: target, heading: row[4],
        excerpt: row[5], firstLine: start, lastLine: end, block: block))
    }
    return links
  }

  package func cached(_ id: UUID) throws -> (String, [Highlight])? {
    var found: (String, [Highlight])?
    try run("SELECT stamp,marks FROM entries WHERE id=?", [id.uuidString]) {
      guard let marks = try? JSONDecoder().decode([Highlight].self, from: Data($0[1].utf8)) else {
        return
      }
      found = ($0[0], marks)
    }
    return found
  }

  package func clearPDF(_ id: UUID) throws {
    try transaction {
      try remove(id, pdf: true)
      try run("UPDATE entries SET stamp='',marks='[]',preview='' WHERE id=?", [id.uuidString])
    }
  }

  package func indexPDF(_ id: UUID, stamp: String, body: String, marks: [Highlight]) throws {
    let json = String(decoding: try JSONEncoder().encode(marks), as: UTF8.self)
    let preview = String(body.prefix(24000)).replacingOccurrences(of: "\u{c}", with: "\n")
    try transaction {
      try remove(id, pdf: true)
      try run(
        "UPDATE entries SET stamp=?,marks=?,preview=? WHERE id=?",
        [stamp, json, preview, id.uuidString])
      for mark in marks {
        try add(id, mark.isHighlight ? .highlight : .comment, mark.text, page: mark.page)
      }
      var field = SearchField.pdf
      for (offset, raw) in body.components(separatedBy: "\u{c}").enumerated() {
        let page = raw.replacingOccurrences(of: "\u{ad}", with: "")
          .replacingOccurrences(
            of: #"(?<=\p{Ll})-\h*\R\h*(?=\p{Ll})"#, with: "", options: .regularExpression)
        if field == .pdf,
          let heading = page.range(
            of: #"(?im)^\h*(?:[0-9IVX]+[.)]?\h+)?(?:references|bibliography)\h*:?\h*$"#,
            options: .regularExpression)
        {
          try add(id, .pdf, String(page[..<heading.lowerBound]), page: offset + 1)
          field = .references
          try add(id, field, String(page[heading.upperBound...]), page: offset + 1)
        } else {
          try add(id, field, page, page: offset + 1)
        }
      }
    }
  }

  package func preview(_ id: UUID, stamp: String) throws -> (body: String, notes: String) {
    var preview = ("", "")
    try run(
      "SELECT CASE WHEN stamp=? AND stamp!='' THEN preview ELSE '' END,substr(notes,1,500) FROM entries WHERE id=?",
      [stamp, id.uuidString]
    ) {
      preview = ($0[0], $0[1])
    }
    return preview
  }

  package func matches(_ query: String) throws -> Set<UUID>? {
    try search(query).map { Set($0.keys) }
  }

  package func search(_ query: String, scope: SearchScope = .everything) throws -> [UUID:
    SearchHit]?
  {
    guard !query.clean.isEmpty else { return nil }
    let terms = SearchTerm.parse(query, scope: scope)
    guard !terms.isEmpty else { return [:] }
    let titleQuery =
      terms.allSatisfy { $0.fields.contains(.title) }
      ? terms.flatMap { SearchTerm.words($0.text) } : []
    var scores = [UUID: Int]()
    var best = [UUID: SearchHit]()
    for (position, term) in terms.enumerated() {
      try Task.checkCancellation()
      let found = try results(term, titleQuery: titleQuery)
      if position == 0 {
        scores = found.mapValues(\.score)
        best = found
      } else {
        for id in scores.keys {
          guard let hit = found[id] else {
            scores[id] = nil
            best[id] = nil
            continue
          }
          scores[id, default: 0] += hit.score
          if hit.score > best[id]!.score { best[id] = hit }
        }
      }
      if scores.isEmpty { break }
    }
    for (id, hit) in best {
      best[id] = SearchHit(
        score: scores[id]!, source: hit.source, excerpt: hit.excerpt, matched: hit.matched)
    }

    return best
  }

  private func results(_ term: SearchTerm, titleQuery: [String]) throws -> [UUID: SearchHit] {
    var hits = [UUID: SearchHit]()
    let words = SearchTerm.words(term.text)
    guard !words.isEmpty else { return hits }
    let phrase = words.joined(separator: " ")
    let fields = term.fields.map { "'\($0.rawValue)'" }.joined(separator: ",")
    // Give every paper one vote per term. A repeated mention or a long
    // bibliography cannot outscore a title by sheer frequency.
    func collect(_ expression: String, fields: String, penalty: Int) throws {
      let sql = """
        SELECT owner,kind,page,snippet(passages,0,char(1),char(2),'…',14),
               CASE WHEN kind='title' THEN text ELSE '' END
        FROM passages WHERE passages MATCH ? AND rowid IN (
          SELECT min(rowid) FROM passages WHERE passages MATCH ? AND kind IN (\(fields)) GROUP BY owner,kind
        )
        """
      try run(sql, [expression, expression]) { row in
        guard let id = UUID(uuidString: row[0]), let field = SearchField(rawValue: row[1]) else {
          return
        }
        let raw = row[3]
        let matched =
          raw.split(separator: "\u{1}", omittingEmptySubsequences: false).dropFirst().first?
          .prefix(while: { $0 != "\u{2}" }) ?? ""
        let excerpt = raw.replacingOccurrences(of: "\u{1}", with: "").replacingOccurrences(
          of: "\u{2}", with: ""
        )
        .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var weight = field.weight
        if field == .title && !titleQuery.isEmpty {
          let title = SearchTerm.words(row[4])
          if title == titleQuery {
            weight = 100
          } else if title.starts(with: titleQuery) {
            weight = 65
          }
        }
        let score = max(1, weight * 10 / penalty)
        guard score > (hits[id]?.score ?? 0) else { return }
        var label = field.label
        if !row[2].isEmpty { label += " · p. " + row[2] }
        if penalty == 3 && !matched.isEmpty { label += " · " + String(matched) }
        hits[id] = SearchHit(
          score: score, source: label, excerpt: excerpt, matched: String(matched))
      }
    }
    // All MATCH strings consist solely of normalized words and fixed operators.
    if term.phrase || term.fields == [.year] {
      try collect("text : \"\(phrase)\"", fields: fields, penalty: 1)
      return hits
    }
    let compact = words.joined()
    let expression =
      words.count > 1 && term.text.contains(where: { "-‐‑".contains($0) })
      ? "{text aliases} : (\"\(phrase)\"* OR \"\(compact)\"*)"
      : "{text aliases} : \"\(phrase)\"*"
    try collect(expression, fields: fields, penalty: 1)
    guard words.count == 1, let word = words.first else { return hits }
    if word.count >= 3 || word.unicodeScalars.contains(where: { $0.value > 0x2fff }) {
      var alternatives = [String]()
      try run("SELECT term FROM terms WHERE instr(term,?)>1 ORDER BY doc DESC LIMIT 64", [word]) {
        alternatives.append("\"\($0[0])\"")
      }
      if !alternatives.isEmpty {
        try collect(
          "text : (" + alternatives.joined(separator: " OR ") + ")", fields: fields, penalty: 2)
      }
    }
    let fuzzy = term.fields.filter { [.title, .author, .tag].contains($0) }
    if !fuzzy.isEmpty, word.count >= 5 {
      if vocabulary == nil {
        var names = Set<String>()
        try run("SELECT names FROM entries") { names.formUnion(SearchTerm.words($0[0])) }
        vocabulary = names
      }
      let similar = term.corrections(in: vocabulary ?? []).prefix(12).map { "\"\($0)\"" }
      if !similar.isEmpty {
        try collect(
          "text : (" + similar.joined(separator: " OR ") + ")",
          fields: fuzzy.map { "'\($0.rawValue)'" }.joined(separator: ","), penalty: 3)
      }
    }
    return hits
  }
}

/// Keep querying and generating excerpts off the main actor. The writer never
/// shares a connection with the reader, including during initial PDF indexing.
package actor SearchReader {
  private let index: SearchIndex
  private var revision = -1
  package init(url: URL) throws { index = try SearchIndex(reader: url) }

  package func search(_ query: String, scope: SearchScope, revision: Int) throws -> [UUID:
    SearchHit]?
  {
    try Task.checkCancellation()
    if self.revision != revision {
      index.vocabulary = nil
      self.revision = revision
    }
    return try index.search(query, scope: scope)
  }
}
