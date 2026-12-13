import CSQLite
import Foundation

package final class SearchIndex {
  private var db: OpaquePointer?
  package init(url: URL?) throws {
    if let url {
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }
    guard sqlite3_open(url?.path ?? ":memory:", &db) == SQLITE_OK else {
      throw Issue("Cannot open the local search index.")
    }
    try run(
      "CREATE VIRTUAL TABLE IF NOT EXISTS documents USING fts5(id UNINDEXED, metadata, notes, body, stamp UNINDEXED, marks UNINDEXED)"
    )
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
  package func matches(_ query: String) throws -> Set<UUID>? {
    let words = query.split(whereSeparator: { $0.isWhitespace }).map {
      "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"*"
    }
    if words.isEmpty { return nil }
    var ids = Set<UUID>()
    try run("SELECT id FROM documents WHERE documents MATCH ?", [words.joined(separator: " AND ")])
    { if let id = UUID(uuidString: $0[0]) { ids.insert(id) } }
    return ids
  }
  package func cached(_ id: UUID) throws -> (String, [Highlight])? {
    var found: (String, [Highlight])?
    try run("SELECT stamp,marks FROM documents WHERE id = ?", [id.uuidString]) {
      found = ($0[0], (try? JSONDecoder().decode([Highlight].self, from: Data($0[1].utf8))) ?? [])
    }
    return found
  }
  package func update(_ p: Paper, notes: String) throws {
    let meta = [p.title, p.authors, p.year, p.venue, p.doi, p.arxiv, p.key, p.abstract, p.tagText]
      .joined(separator: " ")
    if try cached(p.id) == nil {
      try run("INSERT INTO documents VALUES (?,?,?,'','','[]')", [p.id.uuidString, meta, notes])
    } else {
      try run("UPDATE documents SET metadata=?,notes=? WHERE id=?", [meta, notes, p.id.uuidString])
    }
  }
  package func indexPDF(_ id: UUID, stamp: String, body: String, marks: [Highlight]) throws {
    let json = String(decoding: try JSONEncoder().encode(marks), as: UTF8.self)
    try run(
      "UPDATE documents SET body=?,stamp=?,marks=? WHERE id=?",
      [body + "\n" + marks.map(\.text).joined(separator: "\n"), stamp, json, id.uuidString])
  }
}
