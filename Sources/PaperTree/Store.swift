import PaperTreeCore
import SwiftUI
import UniformTypeIdentifiers

enum Source: Hashable {
  case all, favorites, recent, added, mostCited, trash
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
    case .tag(let t): t
    case .folder: "Collection"
    }
  }
}
enum Panel: Identifiable {
  case edit(Paper)
  case folder(Folder)
  case citations(UUID, CitationDirection)
  case tags, preferences
  case libraryTag(String, deleting: Bool)
  var id: String { String(describing: self) }
}

@MainActor final class Store: ObservableObject {
  @Published var papers = [UUID: Paper]()
  @Published var catalog = Catalog()
  @Published var source: Source? = .all
  @Published var selection = Set<UUID>()
  @Published var filter = Filter()
  @Published var panel: Panel?
  @Published var message: String?
  @Published var progress = ""
  @Published var indexing = false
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
  var title: String { current?.name ?? source?.fixedTitle ?? "All Papers" }
  var tags: [String] {
    var unique = [String: String]()
    for p in papers.values where !p.trashed {
      for tag in p.tags { unique[tag.canonical] = min(unique[tag.canonical] ?? tag, tag) }
    }
    return Array(unique.values).alphabetizedTags
  }
  var visible: [Paper] {
    let f = current
    let descendants = f.map { catalog.descendants(of: $0.id) } ?? []
    let search = try? index?.matches(filter.query)
    let smart = try? index?.matches(f?.rule?.query ?? "")
    let result = papers.values.filter { p in
      guard p.trashed == (source == .trash), filter.includes(p, matching: search) else {
        return false
      }
      switch source {
      case .folder:
        if let rule = f?.rule { return rule.includes(p, matching: smart) }
        return !p.collections.isDisjoint(with: descendants)
      case .favorites: return p.favorite
      case .tag(let t): return p.tags.map(\.canonical).contains(t.canonical)
      case .recent: return p.opened != nil
      default: return true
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
    do {
      let lib = try Library(url)
      let json = try lib.read(lib.settings)
      let settings = try json.map { try JSONDecoder().decode(Catalog.self, from: $0) } ?? Catalog()
      let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      let db = try SearchIndex(
        url: base.appendingPathComponent(
          "PaperTree/" + digest(Data(lib.root.path.utf8)) + ".sqlite"))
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
    } catch { message = error.localizedDescription }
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
          let changed = force || old[0] != m || old[1] != n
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
            if pdf > 0 && (!current || force) { pending.insert(id) }
          }
          stamps[id] = [m, n, pdf]
          if old[1] != n { refreshID += 1 }
        } catch { warnings.append(error.localizedDescription) }
      }
      processPDFs()
    } catch { warnings.append(error.localizedDescription) }
    let warning = warnings.prefix(3).joined(separator: "\n")
    if !warning.isEmpty && warning != lastWarning { message = warning }
    lastWarning = warning
  }
  func detailStamp(_ id: UUID) -> [Double] { stamps[id] ?? [] }

  func preview(_ id: UUID) -> (body: String, notes: String) {
    let stamp = stamps[id]?.last ?? 0
    return (try? index?.preview(id, stamp: stamp > 0 ? String(stamp) : "")) ?? ("", "")
  }

  func reindex(_ p: Paper) throws {
    guard let lib = library else { return }
    let notes = String(decoding: try lib.read(lib.notes(p.id)) ?? Data(), as: UTF8.self)
    try index?.update(p, notes: notes)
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
        } catch {
          if Task.isCancelled { return }
          message = error.localizedDescription
        }
      }
      indexing = false
      queueTask = nil
    }
  }
  @discardableResult func save(_ p: Paper) -> Bool {
    guard let lib = library else { return false }
    do {
      metadata[p.id] = try lib.write(p, to: lib.record(p.id), expected: metadata[p.id])
      if papers[p.id]?.citationFingerprint != p.citationFingerprint {
        citations[p.id] = citationCache?.load(for: p)
      }
      papers[p.id] = p
      try reindex(p)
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
  func applyTagDrop(_ drop: TagDrop, adding: Bool = true, undoManager: UndoManager?) {
    guard let library else { return }
    let updates = drop.changes(in: papers, adding: adding)
    guard !updates.isEmpty else { return }
    defer {
      for id in updates.keys { stamps[id] = nil }
      refresh()
    }
    do {
      try library.writeTagUpdates(updates, metadata: metadata)
      let affected = TagDrop(tag: drop.tag, ids: Set(updates.keys))
      undoManager?.registerUndo(withTarget: self) { [weak undoManager, weak library] store in
        guard let library, store.library === library else { return }
        store.applyTagDrop(affected, adding: !adding, undoManager: undoManager)
      }
      undoManager?.setActionName("Add Tag “\(drop.tag)”")
    } catch {
      message = error.localizedDescription
    }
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
  func configure(_ change: (inout Catalog) -> Void) {
    guard let lib = library else { return }
    var copy = catalog
    change(&copy)
    do {
      catalogData = try lib.write(copy, to: lib.settings, expected: catalogData)
      catalog = copy
    } catch {
      message = error.localizedDescription
      refresh()
    }
  }
  func chooseLibrary() {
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
  func load(_ urls: [URL], attach: UUID? = nil) {
    guard progress.isEmpty, let lib = library else { return }
    let folder = current?.rule == nil ? current?.id : nil
    progress = "Preparing import…"
    Task {
      var errors = [String]()
      var added = Set<UUID>()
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
          for var p in entries {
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
            let existing = papers.values.first(where: { p.duplicates($0) })
            if let attach {
              guard var target = papers[attach], target.file.isEmpty else {
                throw Issue("The selected record has changed. Select it again.")
              }
              if let existing, existing.id != attach {
                throw Issue("Duplicate of " + existing.title)
              }
              target.hash = p.hash
              p = target
            } else if let existing {
              if isPDF && existing.file.isEmpty && !existing.trashed {
                var target = existing
                target.hash = p.hash
                p = target
              } else {
                if let folder, !existing.trashed {
                  update([existing.id]) { $0.collections.insert(folder) }
                }
                errors.append(
                  "Already in \(existing.trashed ? "Trash":"library"): " + existing.title)
                continue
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
