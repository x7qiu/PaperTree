import Foundation

package struct LibraryStatistics {
  package struct Problem: Identifiable {
    package let id: URL
    package let title: String
    package let reason: String
  }

  package private(set) var papers = 0
  package private(set) var trash = 0
  package private(set) var metadataOnly = 0
  package private(set) var missing = 0
  package private(set) var broken = 0
  package private(set) var problems = [Problem]()
  package let bytes: Int64

  package init(_ library: Library) throws {
    let files = try LibraryFiles(library.root)
    bytes = files.entries.values.reduce(0) { $0 + $1.bytes }
    let directory = library.root.appendingPathComponent("Papers")
    for name in try library.fm.contentsOfDirectory(atPath: directory.path).sorted() {
      if name.hasPrefix(".") { continue }
      let folder = directory.appendingPathComponent(name)
      do {
        guard let id = UUID(uuidString: name) else { throw Issue("Unrecognized paper folder") }
        let (paper, _) = try library.loadPaper(id)
        if paper.trashed { trash += 1 } else { papers += 1 }
        guard let pdf = library.pdf(paper) else {
          metadataOnly += 1
          continue
        }
        if (try? pdf.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) != true
          || !library.fm.isReadableFile(atPath: pdf.path)
        {
          missing += 1
          problems.append(
            Problem(
              id: folder, title: paper.title.clean.isEmpty ? name : paper.title,
              reason: "Missing or unreadable PDF · " + paper.file))
        }
      } catch {
        broken += 1
        problems.append(
          Problem(id: folder, title: name, reason: "Invalid record · " + error.localizedDescription)
        )
      }
    }
    problems.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
  }
}

/// Capture the names and versions of the portable files. Local search and
/// citation caches live outside this directory and are never transferred.
private struct LibraryFiles: Equatable {
  struct Entry: Equatable {
    let bytes: Int64
    let modified: Date?
  }
  var entries = [String: Entry]()
  var extraItems = [String]()

  init(_ root: URL) throws {
    let fm = FileManager.default
    let keys: Set<URLResourceKey> = [
      .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey,
      .fileSizeKey, .contentModificationDateKey, .ubiquitousItemDownloadingStatusKey,
    ]
    var failed: Error?
    guard
      let walker = fm.enumerator(
        at: root, includingPropertiesForKeys: Array(keys),
        errorHandler: { _, error in
          failed = error
          return false
        })
    else { throw Issue("Cannot read the library folder.") }
    for case let url as URL in walker {
      let path = url.pathComponents.suffix(walker.level).joined(separator: "/")
      if walker.level == 1 && !["Papers", "History", "Library.json", ".DS_Store"].contains(path) {
        extraItems.append(path)
        walker.skipDescendants()
        continue
      }
      let info = try url.resourceValues(forKeys: keys)
      guard info.isSymbolicLink != true, info.isRegularFile == true || info.isDirectory == true
      else {
        throw Issue("The library contains an unsupported file or link at \(path).")
      }
      guard info.ubiquitousItemDownloadingStatus != .notDownloaded, url.pathExtension != "icloud"
      else {
        throw Issue("Download \(path) in Finder before continuing.")
      }
      // Ignore Finder bookkeeping and directory dates, which change during browsing.
      if url.lastPathComponent == ".DS_Store", info.isRegularFile == true { continue }
      if info.isDirectory == true {
        entries[path + "/"] = Entry(bytes: 0, modified: nil)
      } else {
        entries[path] = Entry(
          bytes: Int64(info.fileSize ?? 0), modified: info.contentModificationDate)
      }
    }
    if let failed { throw failed }
    guard entries["Papers/"] != nil else { throw Issue("The Papers folder is unavailable.") }
  }

  func checkDedicatedFolder() throws {
    if let extra = extraItems.first {
      throw Issue(
        "This folder also contains “\(extra)”. Keep only Papers, Library.json and History in the library folder before transferring it."
      )
    }
  }
}

extension Library {
  /// Build beside the destination so publishing the finished result is a
  /// single rename. Neither a partial ZIP nor a partial library replaces a user file.
  private func stage<T>(at destination: URL, build: (URL, LibraryFiles) throws -> T) throws -> (
    LibraryFiles, T
  ) {
    let parent = destination.deletingLastPathComponent().resolvingSymlinksInPath()
    let source = root.resolvingSymlinksInPath()
    var relationship = FileManager.URLRelationship.other
    try fm.getRelationship(&relationship, ofDirectoryAt: source, toItemAt: parent)
    guard relationship == .other else { throw Issue("Choose a destination outside this library.") }
    guard !fm.fileExists(atPath: destination.path) else {
      throw Issue(
        "“\(destination.lastPathComponent)” already exists. Choose a different destination.")
    }
    guard try root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
      throw Issue("Choose the actual library folder before transferring it.")
    }
    let before = try LibraryFiles(root)
    try before.checkDedicatedFolder()
    let scratch = parent.appendingPathComponent(".PaperTree-" + UUID().uuidString)
    try fm.createDirectory(
      at: scratch, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: scratch) }
    let staged = scratch.appendingPathComponent(destination.lastPathComponent)
    let result = try build(staged, before)
    guard try LibraryFiles(root) == before else {
      throw Issue(
        "The library changed during the transfer. Wait for changes to finish and try again.")
    }
    try fm.moveItem(at: staged, to: destination)
    return (before, result)
  }

  package func backupZIP(to destination: URL) throws {
    guard destination.pathExtension.lowercased() == "zip" else {
      throw Issue("Choose a ZIP filename.")
    }
    _ = try stage(at: destination) { staged, _ in
      try runTool(
        "/usr/bin/ditto", ["-c", "-k", "--norsrc", "--keepParent", root.path, staged.path])
      try runTool("/usr/bin/unzip", ["-tqq", staged.path])
    }
  }

  private func runTool(_ executable: String, _ arguments: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    let errors = Pipe()
    process.standardError = errors
    try process.run()
    let detail = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      .clean
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
      throw Issue(
        detail.isEmpty
          ? "Could not create and verify the ZIP. Check available space and permissions." : detail)
    }
  }

  package struct VerifiedMove {
    fileprivate let source: URL
    fileprivate let destination: URL
    fileprivate let original: LibraryFiles
    fileprivate let copy: LibraryFiles

    /// Call only after the new library opens. If either side changed since
    /// verification, preserve both rather than discarding an intervening edit.
    package func trashOriginal(afterOpening opened: Library) throws {
      guard opened.root.path == destination.path, try LibraryFiles(source) == original,
        try LibraryFiles(destination) == copy
      else {
        throw Issue("The library changed during the move. Both copies have been kept.")
      }
      try FileManager.default.trashItem(at: source, resultingItemURL: nil)
    }
  }

  package func prepareMove(to destination: URL) throws -> VerifiedMove {
    let (original, verified) = try stage(at: destination) { staged, before in
      try fm.copyItem(at: root, to: staged)
      let copy = try LibraryFiles(staged)
      guard before.entries.keys == copy.entries.keys, copy.extraItems.isEmpty else {
        throw Issue("The copied library is incomplete. The original is unchanged.")
      }
      for file in before.entries.keys where !file.hasSuffix("/") {
        guard
          fm.contentsEqual(
            atPath: root.appendingPathComponent(file).path,
            andPath: staged.appendingPathComponent(file).path)
        else {
          throw Issue("Could not verify \(file). The original is unchanged.")
        }
      }
      return copy
    }
    return VerifiedMove(source: root, destination: destination, original: original, copy: verified)
  }
}
