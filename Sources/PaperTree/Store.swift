import PaperTreeCore
import SwiftUI
import UniformTypeIdentifiers

enum Source: Hashable {
  case all, favorites, recent, added, mostCited, untagged, trash
  case venue(String, year: String?)
  case folder(UUID)
  case tag(String)
  var fixedTitle: String {
    switch self {
    case .all: "All Papers"
    case .favorites: "Favorites"
    case .added: "Recently Added"
    case .recent: "Recently Opened"
    case .mostCited: "Most Cited"
    case .trash: "Trash"
    case .untagged: "Untagged"
    case .venue: "Venues"
    case .tag(let t): t
    case .folder: "Collection"
    }
  }
}
enum Panel: Identifiable {
  case edit(Paper)
  case folder(Folder)
  case citations(UUID, CitationDirection)
  case tags, preferences, venues
  case libraryTag(String, deleting: Bool)
  case arrangeTag(name: String?, parent: String?)
  var id: String { String(describing: self) }
}

@MainActor final class Store: ObservableObject {
  private var cachedOverview: LibraryOverview?
  var overview: LibraryOverview {
    if let cachedOverview { return cachedOverview }
    let value = LibraryOverview(papers: papers, catalog: catalog)
    cachedOverview = value
    return value
  }
  private var paperRevision = 0
  @Published var papers = [UUID: Paper]() {
    didSet {
      cachedOverview = nil
      paperRevision += 1
    }
  }
  @Published var catalog = Catalog() {
    didSet {
      cachedOverview = nil
      if oldValue.folders != catalog.folders { requestSearch() }
    }
  }
  @Published var source: Source? = .all {
    didSet {
      guard source != oldValue else { return }
      // A tag rename follows the tag and keeps the existing query.
      if case .tag(let name) = oldValue, !tags.contains(name) {
        requestSearch()
        return
      }
      let hadQuery = !filter.query.isEmpty || filter.scope != .everything
      if filter != Filter() { filter = Filter() }
      if !hadQuery { requestSearch() }
    }
  }
  @Published var selection = Set<UUID>()
  @Published var filter = Filter() {
    didSet {
      if oldValue.query != filter.query || oldValue.scope != filter.scope { requestSearch() }
    }
  }
  @Published var panel: Panel?
  @Published var message: String?
  @Published var progress = ""
  @Published var indexing = false
  @Published private(set) var transferring = false
  var pendingNotes = Set<NoteKey>()
  struct NoteJump: Identifiable {
    let id = UUID()
    let key: NoteKey
    let link: NoteBacklink
  }
  @Published var noteJump: NoteJump?
  @Published private(set) var papersWithNotes = Set<UUID>()
  @Published private(set) var marks = [UUID: [Highlight]]()
  @Published var library: Library?
  @Published var refreshID = 0
  @Published private(set) var citations = [UUID: CitationSnapshot]()
  @Published private(set) var updatingCounts = false
  @Published var citationNotice = ""
  private var countTask: Task<Void, Never>?
  private var citationCache: CitationCache?
  private var index: SearchIndex?
  private var metadata = [UUID: Data]()
  private var catalogData: Data?
  private var stamps = [UUID: [Double]]()
  private var queueTask: Task<Void, Never>?
  private var pending = Set<UUID>()
  private var lastWarning = ""
  var selected: [Paper] { selection.compactMap { papers[$0] } }
  var current: Folder? {
    if case .folder(let id) = source { return catalog.folders.first { $0.id == id } }
    return nil
  }
  var title: String {
    if case .venue(let key, let year) = source,
      let venue = overview.venues.first(where: { $0.id == key })
    {
      return venue.label + (year.map { " · " + VenueGroup.yearLabel($0) } ?? "")
    }
    return current?.name ?? source?.fixedTitle ?? "All Papers"
  }
  var tags: [String] { overview.tags }
  private var indexedAliases: [String: String]?
  private var reader: SearchReader?
  private var searchTask: Task<Void, Never>?
  private var completedRevision = -1
  @Published private(set) var searching = false
  @Published private var hits: [UUID: SearchHit]?
  @Published private var smartHits: [UUID: SearchHit]?

  var searchHits: [UUID: SearchHit]? { hits ?? smartHits }

  // Moving a paper to Trash need not change the text index. Indexing a PDF
  // need not change the paper record. Both can change a saved search.
  struct SmartCountRequest: Equatable {
    let rule: Filter
    let papers: Int
    let index: Int
  }

  func countRequest(for rule: Filter) -> SmartCountRequest {
    SmartCountRequest(rule: rule, papers: paperRevision, index: index?.revision ?? -1)
  }

  func smartCount(_ request: SmartCountRequest) async throws -> Int? {
    try await reader?.count(
      matching: request.rule, papers: papers, overview: overview, revision: request.index)
  }

  private func requestSearch(indexChanged: Bool = false) {
    guard let reader, let index else { return }
    if indexChanged && (searching || completedRevision == index.revision) { return }
    searchTask?.cancel()
    let query = filter
    let rule = current?.rule ?? Filter()
    if query.query.clean.isEmpty { hits = nil }
    if rule.query.clean.isEmpty { smartHits = nil } else if smartHits == nil { smartHits = [:] }
    guard !query.query.clean.isEmpty || !rule.query.clean.isEmpty else {
      completedRevision = index.revision
      searching = false
      return
    }
    searching = true
    let revision = index.revision
    searchTask = Task { [weak self] in
      do {
        if !indexChanged { try await Task.sleep(for: .milliseconds(150)) }
        let direct = try await reader.search(query.query, scope: query.scope, revision: revision)
        let saved = try await reader.search(rule.query, scope: rule.scope, revision: revision)
        guard let self, !Task.isCancelled else { return }
        self.hits = direct
        self.smartHits = saved
        self.completedRevision = revision
        self.searching = false
        if !self.selection.isEmpty { self.selection.formIntersection(Set(self.visible.map(\.id))) }
        if revision != index.revision { self.requestSearch(indexChanged: true) }
      } catch {
        guard let self, !Task.isCancelled else { return }
        self.searching = false
        self.completedRevision = revision
        self.hits = query.query.clean.isEmpty ? nil : [:]
        self.smartHits = rule.query.clean.isEmpty ? nil : [:]
        self.message = "Search failed. " + error.localizedDescription
      }
    }
  }

  var visible: [Paper] {
    let f = current
    let libraryInfo = overview
    let tagMembers: Set<UUID>
    if case .tag(let tag) = source {
      tagMembers = libraryInfo.tagMembers[tag.canonical] ?? []
    } else {
      tagMembers = []
    }
    let search = hits.map { Set($0.keys) }
    let smart = smartHits.map { Set($0.keys) }
    let result = papers.values.filter { p in
      guard p.trashed == (source == .trash),
        filter.includes(p, matching: search, displayVenue: libraryInfo.venue(for: p))
      else {
        return false
      }
      switch source {
      case .folder(let id):
        if let rule = f?.rule {
          return rule.includes(p, matching: smart, displayVenue: libraryInfo.venue(for: p))
        }
        return libraryInfo.collectionMembers[id]?.contains(p.id) == true
      case .favorites: return p.favorite
      case .tag: return tagMembers.contains(p.id)
      case .untagged: return libraryInfo.untagged.contains(p.id)
      case .venue(let key, let year): return libraryInfo.matches(p, venue: key, year: year)
      case .recent: return p.opened != nil
      default: return true
      }
    }
    if let ranked = searchHits, source != .mostCited && source != .recent && source != .added {
      return result.sorted {
        let a = ranked[$0.id]?.score ?? 0
        let b = ranked[$1.id]?.score ?? 0
        return a == b ? $0.added > $1.added : a > b
      }
    }
    if source == .mostCited {
      return result.sorted {
        let a = citations[$0.id]?.work.count ?? -1
        let b = citations[$1.id]?.work.count ?? -1
        return a == b ? $0.title.localizedStandardCompare($1.title) == .orderedAscending : a > b
      }
    }
    if source == .recent {
      return Array(
        result.sorted { ($0.opened ?? .distantPast) > ($1.opened ?? .distantPast) }.prefix(50))
    }
    if source == .added { return Array(result.sorted { $0.added > $1.added }.prefix(50)) }
    return result
  }
  init() {
    if let path = UserDefaults.standard.string(forKey: "libraryRoot") {
      let url = URL(fileURLWithPath: path)
      guard FileManager.default.fileExists(atPath: url.appendingPathComponent("Papers").path) else {
        message =
          "Your previous library is unavailable. Check that the folder is mirrored on this Mac, then choose it again."
        return
      }
      open(url)
    } else {
      open(
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
          .appendingPathComponent("PaperTree Library"))
    }
  }
  func open(_ url: URL) {
    guard !transferring else { return }
    do { try activate(url) } catch { message = error.localizedDescription }
  }

  private func activate(_ url: URL) throws {
    let lib = try Library(url)
    let json = try lib.read(lib.settings)
    let settings = try json.map { try JSONDecoder().decode(Catalog.self, from: $0) } ?? Catalog()
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    let dbURL = base.appendingPathComponent(
      "PaperTree/" + digest(Data(lib.root.path.utf8)) + ".sqlite")
    let db = try SearchIndex(url: dbURL)
    let newReader = try SearchReader(url: dbURL)
    searchTask?.cancel()
    reader = newReader
    countTask?.cancel()
    countTask = nil
    updatingCounts = false
    citationNotice = ""
    citations = [:]
    citationCache = CitationCache(
      folder: base.appendingPathComponent(
        "PaperTree/Citations/" + digest(Data(lib.root.path.utf8))))
    queueTask?.cancel()
    queueTask = nil
    pending = []
    indexing = false
    index = db
    catalogData = json
    catalog = settings
    noteJump = nil
    library = lib
    metadata = [:]
    papers = [:]
    papersWithNotes = []
    marks = [:]
    stamps = [:]
    selection = []
    source = .all
    filter = Filter()
    UserDefaults.standard.set(lib.root.path, forKey: "libraryRoot")
    refresh()
  }

  enum Transfer { case move, backup }

  func transfer(_ operation: Transfer, to destination: URL) async throws {
    guard let lib = library, progress.isEmpty else {
      throw Issue("Wait for the current operation to finish.")
    }
    guard !pendingNotes.contains(where: { $0.root == lib.root }) else {
      throw Issue("Save your pending note changes before continuing.")
    }
    transferring = true
    progress =
      operation == .move ? "Copying and verifying library…" : "Creating and verifying backup…"
    defer {
      progress = ""
      transferring = false
    }
    switch operation {
    case .backup:
      try await Task.detached(priority: .userInitiated) {
        try lib.backupZIP(to: destination)
      }.value
    case .move:
      let move = try await Task.detached(priority: .userInitiated) {
        try lib.prepareMove(to: destination)
      }.value
      guard library === lib else {
        throw Issue("The active library changed. Both copies were kept.")
      }
      do {
        try activate(destination)
      } catch {
        throw Issue(
          "Could not open the copy. Your original library remains active. "
            + error.localizedDescription)
      }
      guard let opened = library, lastWarning.isEmpty else {
        throw Issue(
          "The new library opened with warnings. The original was kept at " + lib.root.path)
      }
      progress = "Finishing move…"
      do {
        try await Task.detached(priority: .userInitiated) {
          try move.trashOriginal(afterOpening: opened)
        }.value
      } catch {
        throw Issue(
          "The new library is active. The original remains at " + lib.root.path + ". "
            + error.localizedDescription)
      }
    }
  }

  func refresh(force: Bool = false) {
    guard let lib = library, let index else { return }
    var warnings = [String]()
    do {
      let data = try lib.read(lib.settings)
      if let data, data != catalogData {
        catalog = try JSONDecoder().decode(Catalog.self, from: data)
        catalogData = data
      }
      let regroup = indexedAliases != catalog.venueAliases
      let ids = Set(try lib.list())
      for id in Set(papers.keys).subtracting(ids) {
        citations[id] = nil
        papers[id] = nil
        metadata[id] = nil
        papersWithNotes.remove(id)
        marks[id] = nil
        stamps[id] = nil
        selection.remove(id)
      }
      for id in ids {
        do {
          let m = lib.stamp(lib.record(id))
          let n = lib.stamp(lib.notes(id))
          if m == 0 { continue }
          let old = stamps[id] ?? [-1, -1, -1]
          let changed = force || regroup || old[0] != m || old[1] != n
          if changed {
            let (p, data) = try lib.loadPaper(id)
            if papers[id]?.citationFingerprint != p.citationFingerprint {
              citations[id] = citationCache?.load(for: p)
            }
            papers[id] = p
            metadata[id] = data
            try reindex(p)
          }
          guard let p = papers[id] else { continue }
          let pdf = lib.pdf(p).map(lib.stamp) ?? 0
          if pdf != old[2] || force {
            let cache = try index.cached(id)
            let current = pdf > 0 && cache?.0 == String(pdf)
            marks[id] = current ? cache?.1 : nil
            if !current, let cache, !cache.0.isEmpty { try index.clearPDF(id) }
            if pdf > 0 && (!current || force) { pending.insert(id) }
          }
          stamps[id] = [m, n, pdf]
          if old[1] != n { refreshID += 1 }
        } catch { warnings.append(error.localizedDescription) }
      }
      indexedAliases = catalog.venueAliases
      if case .venue(let key, let year) = source {
        if let group = overview.venues.first(where: { $0.id == key }) {
          if let year, group.yearCounts[year] == nil { source = .venue(key, year: nil) }
        } else {
          source = .all
        }
      }
      requestSearch(indexChanged: true)
      processPDFs()
    } catch { warnings.append(error.localizedDescription) }
    let warning = warnings.prefix(3).joined(separator: "\n")
    if !warning.isEmpty && warning != lastWarning { message = warning }
    lastWarning = warning
  }
  func detailStamp(_ id: UUID) -> [Double] { stamps[id] ?? [] }

  func noteBacklinks(to id: UUID) -> [NoteBacklink] {
    ((try? index?.backlinks(to: id)) ?? []).filter { papers[$0.source]?.trashed == false }
  }

  func citationSuggestions(_ query: String, excluding id: UUID) async throws -> [Paper] {
    guard let reader, let index else { return [] }
    let matches = try await reader.search(query, scope: .metadata, revision: index.revision)
    guard self.index === index else { return [] }
    let candidates = matches.map { $0.keys.compactMap { papers[$0] } } ?? Array(papers.values)
    let ranked = candidates.filter { !$0.trashed && $0.id != id }.sorted { a, b in
      let left = matches?[a.id]?.score ?? 0, right = matches?[b.id]?.score ?? 0
      if left != right { return left > right }
      if matches == nil { return (a.opened ?? a.added) > (b.opened ?? b.added) }
      return a.title.localizedStandardCompare(b.title) == .orderedAscending
    }
    return Array(ranked.prefix(8))
  }

  func preview(_ id: UUID) -> (body: String, notes: String) {
    let stamp = stamps[id]?.last ?? 0
    return (try? index?.preview(id, stamp: stamp > 0 ? String(stamp) : "")) ?? ("", "")
  }

  func reindex(_ p: Paper) throws {
    guard let lib = library else { return }
    let notes = String(decoding: try lib.read(lib.notes(p.id)) ?? Data(), as: UTF8.self)
    try index?.update(p, notes: notes, displayVenue: catalog.venueName(p.venue))
    let hasNotes = !notes.clean.isEmpty
    if papersWithNotes.contains(p.id) != hasNotes {
      if hasNotes { papersWithNotes.insert(p.id) } else { papersWithNotes.remove(p.id) }
    }
  }
  private func processPDFs() {
    guard queueTask == nil, !pending.isEmpty, let lib = library else { return }
    indexing = true
    queueTask = Task {
      while let id = pending.popFirst() {
        guard let p = papers[id], let pdf = lib.pdf(p) else { continue }
        let stamp = lib.stamp(pdf)
        do {
          let data = try await Task.detached(priority: .utility) { try Reader.extract(pdf) }.value
          if Task.isCancelled { return }
          guard let current = papers[id], lib.pdf(current) == pdf, lib.stamp(pdf) == stamp else {
            continue
          }
          try index?.indexPDF(id, stamp: String(stamp), body: data.0, marks: data.1)
          marks[id] = data.1
          if pending.count.isMultiple(of: 10) { requestSearch(indexChanged: true) }
        } catch {
          if Task.isCancelled { return }
          message = error.localizedDescription
        }
      }
      indexing = false
      queueTask = nil
      requestSearch(indexChanged: true)
    }
  }
  @discardableResult func save(_ p: Paper) -> Bool {
    guard !transferring, let lib = library else { return false }
    do {
      metadata[p.id] = try lib.write(p, to: lib.record(p.id), expected: metadata[p.id])
      if papers[p.id]?.citationFingerprint != p.citationFingerprint {
        citations[p.id] = citationCache?.load(for: p)
      }
      papers[p.id] = p
      try reindex(p)
      requestSearch(indexChanged: true)
      return true
    } catch {
      message = error.localizedDescription
      refresh()
      return false
    }
  }
  func update(_ ids: Set<UUID>, _ change: (inout Paper) -> Void) {
    for id in ids {
      if var p = papers[id] {
        change(&p)
        if !save(p) { break }
      }
    }
  }
  func applyPaperDrop(_ drop: PaperDrop, adding: Bool = true, undoManager: UndoManager?) {
    guard let library, !transferring else { return }
    let action: String
    switch drop.target {
    case .tag(let tag): action = "Add Tag “\(tag)”"
    case .collection(let id):
      guard let folder = catalog.manualCollection(id) else { return }
      action = "Add to “\(folder.name)”"
    }
    let updates = drop.changes(in: papers, adding: adding)
    guard !updates.isEmpty else { return }
    defer {
      for id in updates.keys { stamps[id] = nil }
      refresh()
    }
    do {
      try library.writePaperUpdates(updates, metadata: metadata) {
        // A sync may have removed the destination while the drag was in flight.
        if case .collection = drop.target, try library.read(library.settings) != catalogData {
          throw Issue("Collections changed. Review the library and try again.")
        }
      }
      let affected = PaperDrop(drop.target, ids: Set(updates.keys))
      undoManager?.registerUndo(withTarget: self) { [weak undoManager, weak library] store in
        guard let library, store.library === library else { return }
        store.applyPaperDrop(affected, adding: !adding, undoManager: undoManager)
      }
      undoManager?.setActionName(action)
    } catch {
      message = error.localizedDescription
    }
  }

  func moveCollection(_ id: UUID, under parent: UUID?, undoManager: UndoManager?) {
    guard let library, let folder = catalog.manualCollection(id),
      catalog.canMoveCollection(id, under: parent),
      configure({ $0.moveCollection(id, under: parent) })
    else { return }
    undoManager?.registerUndo(withTarget: self) { [weak undoManager, weak library] store in
      guard let library, store.library === library,
        let current = store.catalog.manualCollection(id), current.parent == parent
      else { return }
      store.moveCollection(id, under: folder.parent, undoManager: undoManager)
    }
    undoManager?.setActionName("Move Collection “\(folder.name)”")
  }

  func moveTag(_ name: String, under parent: String?, undoManager: UndoManager?) {
    guard let library, catalog.canMoveTag(name, under: parent) else { return }
    let available = tags
    guard available.contains(name), parent.map(available.contains) ?? true else { return }
    let previous = catalog.parentTag(of: name)
    guard configure({ $0.placeTag(name, under: parent) }) else { return }
    undoManager?.registerUndo(withTarget: self) { [weak undoManager, weak library] store in
      guard let library, store.library === library, store.catalog.parentTag(of: name) == parent
      else { return }
      store.moveTag(name, under: previous, undoManager: undoManager)
    }
    undoManager?.setActionName("Move Tag “\(name)”")
  }

  func applyTagChange(_ change: TagChange) throws {
    guard let library, progress.isEmpty else { throw Issue("Wait for the import to finish.") }
    do {
      try library.apply(change, metadata: metadata, catalogData: catalogData)
    } catch {
      stamps.removeAll()
      refresh()
      throw error
    }
    // Reload the records and their search entries through the normal sync path.
    // Do not depend on file timestamps having changed within the same tick.
    for id in change.papers.keys { stamps[id] = nil }
    refresh()
    filter = change.updating(filter)
    if case .tag(let selected) = source, selected.canonical == change.original.canonical {
      source = change.destination.map(Source.tag) ?? .all
    }
    selection.formIntersection(Set(visible.map(\.id)))
  }
  @discardableResult func configure(_ change: (inout Catalog) -> Void) -> Bool {
    guard !transferring, let lib = library else { return false }
    var copy = catalog
    change(&copy)
    do {
      catalogData = try lib.write(copy, to: lib.settings, expected: catalogData)
      catalog = copy
      if indexedAliases != copy.venueAliases { refresh() }
      return true
    } catch {
      message = error.localizedDescription
      refresh()
      return false
    }
  }
  func chooseLibrary() {
    guard progress.isEmpty else { return }
    let picker = NSOpenPanel()
    picker.canChooseDirectories = true
    picker.canChooseFiles = false
    picker.canCreateDirectories = true
    picker.prompt = "Use Library"
    picker.message =
      "Choose a PaperTree library or an empty folder. For sync, choose a mirrored Google Drive folder. This switches libraries without moving files."
    if picker.runModal() == .OK, let url = picker.url { open(url) }
  }
  func openPDF(_ p: Paper) {
    guard let url = library?.pdf(p), NSWorkspace.shared.open(url) else {
      message = "No accessible PDF. Attach a PDF or check the mirrored folder."
      return
    }
    update([p.id]) { $0.opened = Date() }
  }
  func rename() {
    guard let lib = library else { return }
    for p in selected where !p.file.isEmpty && p.file != p.filename(catalog.naming) {
      do {
        let (new, data) = try lib.rename(p, pattern: catalog.naming, expected: metadata[p.id])
        papers[p.id] = new
        metadata[p.id] = data
      } catch {
        message = error.localizedDescription
        break
      }
    }
  }
  func copy(_ s: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(s, forType: .string)
  }
  func export() {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "References.bib"
    let refs = selected.map(BibTeX.export).joined(separator: "\n")
    if panel.runModal() == .OK, let url = panel.url {
      do { try refs.write(to: url, atomically: true, encoding: .utf8) } catch {
        message = error.localizedDescription
      }
    }
  }
  func browse(attach: UUID? = nil) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes =
      attach == nil ? [.pdf, UTType(filenameExtension: "bib") ?? .plainText] : [.pdf]
    panel.allowsMultipleSelection = attach == nil
    if panel.runModal() == .OK { load(panel.urls, attach: attach) }
  }
  func load(
    _ urls: [URL], attach: UUID? = nil,
    review: @escaping @MainActor (ImportReview) -> ImportReview.Choice = { $0.ask() }
  ) {
    guard progress.isEmpty, let lib = library else { return }
    let folder = current?.rule == nil ? current?.id : nil
    let collection = folder == nil ? nil : current?.name
    progress = "Preparing import…"
    Task {
      var errors = [String]()
      var added = Set<UUID>()
      var skipDuplicates = false
      for (i, url) in urls.enumerated() {
        progress = "Importing \(i+1) of \(urls.count)"
        do {
          let isPDF = url.pathExtension.lowercased() == "pdf"
          let entries = try await Task.detached(priority: .userInitiated) { () throws -> [Paper] in
            if isPDF { return [try Reader.inspect(url)] }
            guard url.pathExtension.lowercased() == "bib" else {
              throw Issue("Choose PDF or BibTeX files.")
            }
            return BibTeX.parse(try String(contentsOf: url, encoding: .utf8))
          }.value
          if entries.isEmpty { throw Issue("No valid entries in " + url.lastPathComponent) }
          for (entryIndex, entry) in entries.enumerated() {
            var p = entry
            if attach == nil, isPDF, catalog.lookup, !p.doi.isEmpty || !p.arxiv.isEmpty {
              var lookup = p
              if !lookup.arxiv.isEmpty { lookup.doi = "" }
              if let result = try? await Metadata.fetch(lookup) { p.apply(result) }
              if !p.arxiv.isEmpty && i + 1 < urls.count { try? await Task.sleep(for: .seconds(3)) }
            }
            guard lib === library else {
              progress = ""
              return
            }
            if let attach {
              guard var target = papers[attach], target.file.isEmpty else {
                throw Issue("The selected record has changed. Select it again.")
              }
              if let other = papers.values.first(where: { $0.id != attach && p.duplicates($0) }) {
                throw Issue("Duplicate of " + other.title)
              }
              target.hash = p.hash
              p = target
            } else if let match = ImportMatch.find(in: papers, incoming: p) {
              let existing = match.existing
              if isPDF && existing.file.isEmpty && !existing.trashed && match.reason != .title {
                // A known metadata-only record has no file to overwrite.
                p = existing
                p.hash = entry.hash
              } else {
                if skipDuplicates { continue }
                let expected = metadata[existing.id]
                let stamp = lib.pdf(existing).map(lib.stamp) ?? 0
                let prompt = ImportReview(
                  match: match, incoming: p, url: url, isPDF: isPDF,
                  hasMore: i + 1 < urls.count || entryIndex + 1 < entries.count,
                  collection: folder.map { existing.collections.contains($0) } == true
                    ? nil : collection)
                let choice = review(prompt)
                guard library === lib, papers[existing.id] == existing, let expected,
                  expected == metadata[existing.id]
                else {
                  throw Issue("The library copy changed. Review it and import again.")
                }
                switch choice {
                case .skipRemaining:
                  skipDuplicates = true
                  continue
                case .keep:
                  if let folder, !existing.trashed, !existing.collections.contains(folder) {
                    update([existing.id]) { $0.collections.insert(folder) }
                  }
                  continue
                case .separate:
                  break
                case .replace(let updateDetails):
                  let target = match.replacement(
                    from: p, updateDetails: updateDetails, folder: folder)
                  if isPDF && !existing.file.isEmpty {
                    let incomingHash = p.hash
                    let (updated, data) = try await Task.detached(priority: .userInitiated) {
                      try lib.replacePDF(
                        from: url, hash: incomingHash, for: target, expected: expected,
                        originalStamp: stamp)
                    }.value
                    guard library === lib else {
                      progress = ""
                      return
                    }
                    metadata[updated.id] = data
                    if existing.citationFingerprint != updated.citationFingerprint {
                      citations[updated.id] = citationCache?.load(for: updated)
                    }
                    papers[updated.id] = updated
                    // Force fresh PDF text and annotation data even on volumes
                    // whose modification timestamps have low precision.
                    stamps[updated.id] = nil
                    marks[updated.id] = nil
                    pending.insert(updated.id)
                    added.insert(updated.id)
                    try index?.clearPDF(updated.id)
                    continue
                  }
                  p = target
                  if isPDF { p.hash = entry.hash }
                }
              }
            }
            if let folder { p.collections.insert(folder) }
            if p.key.isEmpty { p.key = p.suggestedKey }
            let key = p.key
            var n = 2
            while papers.values.contains(where: { $0.key == p.key && $0.id != p.id }) {
              p.key = key + String(n)
              n += 1
            }
            if isPDF { try lib.attach(url, to: &p, pattern: catalog.naming) }
            if save(p) { added.insert(p.id) }
          }
        } catch { errors.append(error.localizedDescription) }
      }
      if !added.isEmpty {
        if folder == nil { source = .all }
        filter = Filter()
        selection = added
      }
      progress = ""
      refresh()
      if !errors.isEmpty {
        message =
          errors.prefix(8).joined(separator: "\n")
          + (errors.count > 8 ? "\nAnd \(errors.count-8) more." : "")
      }
    }
  }
}

extension Store {
  var activePapers: [Paper] { papers.values.filter { !$0.trashed } }
  var mostCitedCount: Int? {
    let counts = activePapers.compactMap { citations[$0.id]?.work.count }
    return counts.count > 1 ? counts.filter { $0 > 0 }.max() : nil
  }

  func saveCitations(_ value: CitationSnapshot, for paper: Paper) throws {
    guard let current = papers[paper.id], value.matches(current), let citationCache else {
      throw Issue("This paper has changed. Close this panel and try again.")
    }
    try citationCache.save(value, for: current)
    citations[current.id] = value
  }

  func cancelCounts() { countTask?.cancel() }

  func refreshCounts(using service: OpenAlex = OpenAlex()) {
    guard !updatingCounts, let lib = library else { return }
    let active = activePapers
    var matched = [String: [Paper]]()
    var unmatched = [String: [Paper]]()
    for p in active {
      if let id = citations[p.id]?.work.id {
        matched[id, default: []].append(p)
      } else if let doi = p.citationDOI, !doi.contains(","), !doi.contains("|") {
        unmatched[doi, default: []].append(p)
      }
    }
    let eligible =
      matched.values.reduce(0) { $0 + $1.count } + unmatched.values.reduce(0) { $0 + $1.count }
    guard eligible > 0 else {
      citationNotice = "Select a paper and use Find Match first."
      return
    }
    updatingCounts = true
    citationNotice = "Contacting OpenAlex…"
    countTask = Task {
      var refreshed = 0
      var checked = 0
      defer {
        if lib === library {
          updatingCounts = false
          countTask = nil
        }
      }
      do {
        for (byID, groups) in [(true, matched), (false, unmatched)] {
          let keys = groups.keys.sorted()
          for start in stride(from: 0, to: keys.count, by: 25) {
            try Task.checkCancellation()
            if checked > 0 { try await Task.sleep(for: .milliseconds(350)) }
            let chunk = Array(keys[start..<min(start + 25, keys.count)])
            let result = try await service.batch(chunk, byID: byID)
            try Task.checkCancellation()
            guard lib === library else { return }
            for key in chunk {
              for p in groups[key] ?? [] {
                checked += 1
                guard let work = result[key], let current = papers[p.id], !current.trashed,
                  current.citationFingerprint == p.citationFingerprint
                else { continue }
                try saveCitations(
                  CitationSnapshot(paper: p, work: work, previous: citations[p.id]), for: p)
                refreshed += 1
              }
            }
            citationNotice = "Checked \(checked) of \(eligible) papers…"
          }
        }
        citationNotice = "Updated \(refreshed) of \(active.count)."
        if checked > refreshed { citationNotice += " \(checked-refreshed) not found." }
        let remaining = active.count - eligible
        if remaining > 0 {
          citationNotice += remaining == 1 ? " 1 needs a match." : " \(remaining) need a match."
        }
      } catch {
        guard lib === library else { return }
        citationNotice =
          "Updated \(refreshed). "
          + (Task.isCancelled ? "Refresh stopped." : error.localizedDescription)
      }
    }
  }
}
