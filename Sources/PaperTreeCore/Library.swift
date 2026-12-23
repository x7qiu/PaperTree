import Foundation

/// A portable library. Only the index is disposable. History files are immutable
/// so that sync services can carry both versions of concurrent edits.
package final class Library {
  package let root: URL
  let fm = FileManager.default
  let encoder: JSONEncoder = {
    let e = JSONEncoder()
    e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return e
  }()
  package init(_ root: URL) throws {
    self.root = root.standardizedFileURL
    try fm.createDirectory(
      at: self.root.appendingPathComponent("Papers"), withIntermediateDirectories: true)
  }
  package var settings: URL { root.appendingPathComponent("Library.json") }
  package func directory(_ id: UUID) -> URL {
    root.appendingPathComponent("Papers/" + id.uuidString)
  }
  package func record(_ id: UUID) -> URL { directory(id).appendingPathComponent("metadata.json") }
  package func notes(_ id: UUID) -> URL { directory(id).appendingPathComponent("notes.md") }
  package func pdf(_ p: Paper) -> URL? {
    guard !p.file.isEmpty, !p.file.contains("/"), p.file.lowercased().hasSuffix(".pdf") else {
      return nil
    }
    return directory(p.id).appendingPathComponent(p.file)
  }
  package func read(_ url: URL) throws -> Data? {
    do { return try Data(contentsOf: url) } catch let e as CocoaError
      where e.code == .fileReadNoSuchFile
    { return nil }
  }
  package func history(_ url: URL) -> URL {
    url.deletingLastPathComponent().appendingPathComponent("History/" + url.lastPathComponent)
  }
  func backup(_ data: Data, at url: URL) throws {
    let folder = history(url)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    let backup = folder.appendingPathComponent(digest(data) + "." + url.pathExtension)
    if !fm.fileExists(atPath: backup.path) { try data.write(to: backup, options: .atomic) }
  }
  package func save(_ data: Data, to url: URL, expected: Data?) throws {
    let onDisk = try read(url)
    if onDisk == data { return }
    if let onDisk { try backup(onDisk, at: url) }
    try backup(data, at: url)
    guard onDisk == expected else {
      throw Issue(
        "Another edit to \(url.lastPathComponent) was detected. Both versions are saved in History. Review them before editing again."
      )
    }
    try data.write(to: url, options: .atomic)
  }
  package func write<T: Encodable>(_ value: T, to url: URL, expected: Data?) throws -> Data {
    let data = try encoder.encode(value)
    try save(data, to: url, expected: expected)
    return data
  }
  package func list() throws -> [UUID] {
    try fm.contentsOfDirectory(atPath: root.appendingPathComponent("Papers").path).compactMap(
      UUID.init(uuidString:))
  }
  package func attach(_ url: URL, to p: inout Paper, pattern: String) throws {
    let folder = directory(p.id)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    p.file = p.filename(pattern)
    guard let destination = pdf(p) else { throw Issue("Invalid PDF name") }
    try fm.copyItem(at: url, to: destination)
  }
  package func rename(_ old: Paper, pattern: String, expected: Data?) throws -> (Paper, Data) {
    var p = old
    p.file = p.filename(pattern)
    guard let src = pdf(old), let dst = pdf(p), src != dst, let expected else {
      throw Issue("This paper has no PDF to rename or its name is unchanged.")
    }
    try fm.moveItem(at: src, to: dst)
    do { return (p, try write(p, to: record(p.id), expected: expected)) } catch {
      try? fm.moveItem(at: dst, to: src)
      throw error
    }
  }
  package func loadPaper(_ id: UUID) throws -> (Paper, Data) {
    let data = try Data(contentsOf: record(id))
    let p = try JSONDecoder().decode(Paper.self, from: data)
    guard p.id == id, p.file.isEmpty || pdf(p) != nil else {
      throw Issue("Broken record in " + directory(id).path)
    }
    return (p, data)
  }
  package func versions(_ url: URL) -> [URL] {
    let items =
      (try? fm.contentsOfDirectory(
        at: history(url), includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    return items.filter { $0.pathExtension == url.pathExtension }.sorted { stamp($0) > stamp($1) }
  }
  package func stamp(_ url: URL) -> Double {
    // URLs can cache resource values across an atomic replacement.
    var fresh = url
    fresh.removeCachedResourceValue(forKey: .contentModificationDateKey)
    return
      (try? fresh.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate?
      .timeIntervalSince1970) ?? 0
  }
}

extension Library {
  /// Keep a multi-paper edit together, including when a later write fails.
  package func writePaperUpdates(
    _ updates: [UUID: Paper], metadata: [UUID: Data],
    finish: () throws -> Void = {}
  ) throws {
    let stale = Issue("A selected paper changed. Refresh the library and try again.")
    var saved: [(url: URL, before: Data, after: Data)] = []
    do {
      for id in updates.keys.sorted() {
        guard let original = metadata[id], let paper = updates[id], paper.id == id else {
          throw stale
        }
        let url = record(id)
        let after = try write(paper, to: url, expected: original)
        saved.append((url, original, after))
      }
      try finish()
    } catch {
      var failed = 0
      for item in saved.reversed() {
        do { try save(item.before, to: item.url, expected: item.after) } catch { failed += 1 }
      }
      if failed > 0 {
        throw Issue(
          "Paper update interrupted. Could not restore \(failed) records. Review their metadata history before retrying."
        )
      }
      throw error
    }
  }
}
