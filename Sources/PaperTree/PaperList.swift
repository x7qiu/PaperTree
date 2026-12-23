import PaperTreeCore
import SwiftUI

struct PaperRow: Identifiable {
  let paper: Paper
  let venue: String
  let citationCount: Int?
  var id: UUID { paper.id }
  var countKey: Int { citationCount ?? -1 }

  static func ordered(_ rows: [Self], by sort: [KeyPathComparator<Self>]) -> [Self] {
    guard let primary = sort.first else { return rows }
    let sorted = rows.sorted(using: sort)
    // An unqueried paper is different from a paper with zero citations.
    guard primary.keyPath == \Self.countKey, primary.order == .forward else { return sorted }
    return sorted.filter { $0.citationCount != nil } + sorted.filter { $0.citationCount == nil }
  }
}

struct PaperList: View {
  @EnvironmentObject var s: Store
  @ViewState var sort = [KeyPathComparator<PaperRow>]()
  @Environment(\.colorScheme) private var appearance

  private var rows: [PaperRow] {
    let visible = s.visible
    let papers =
      sort.isEmpty && s.searchHits == nil && s.source != .recent && s.source != .mostCited
      ? visible.sorted { $0.added > $1.added } : visible
    return PaperRow.ordered(
      papers.map {
        PaperRow(
          paper: $0, venue: s.overview.venue(for: $0), citationCount: s.citations[$0.id]?.work.count
        )
      }, by: sort)
  }

  var body: some View {
    let items = rows
    let leader = s.mostCitedCount
    if items.isEmpty && s.papers.isEmpty {
      EmptyLibrary()
    } else {
      Table(items, selection: $s.selection, sortOrder: $sort) {
        TableColumn("Title", value: \.paper.title) { row in
          let p = row.paper
          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
              Image(
                systemName: p.favorite ? "star.fill" : p.file.isEmpty ? "doc.text" : "doc.richtext"
              )
              .foregroundStyle(
                s.selection.contains(p.id) ? Color.primary : (p.favorite ? Color.amber : Color.pine)
              )
              Text(p.title).lineLimit(2).help(p.title)
              PaperIndicators(store: s, id: p.id).fixedSize()
            }
            if let hit = s.searchHits?[p.id] {
              SearchContext(hit: hit, selected: s.selection.contains(p.id))
            }
          }.padding(.vertical, 6)
            .background(LibraryRowMarker(.paper(p.id)))
        }.width(min: 150, ideal: 206)
        TableColumn("First Author", value: \.paper.first).width(min: 72, ideal: 88)
        TableColumn("Year", value: \.paper.year).width(min: 38, ideal: 40, max: 62)
        TableColumn("Venue", value: \.venue) { row in
          Text(verbatim: row.venue).lineLimit(1).help(row.paper.venue)
        }.width(min: 48, ideal: 76)
        TableColumn("Tags", value: \.paper.tagText) { row in
          PaperTagsCell(tags: row.paper.displayTags, selected: s.selection.contains(row.id))
            .environmentObject(s)
        }.width(min: 56, ideal: 77)
        TableColumn("Citations", value: \.countKey) { row in
          CitationCountCell(record: s.citations[row.id], maximum: row.paper.trashed ? nil : leader)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .background(LibraryRowMarker(.paper(row.id)))
        }.width(min: 67, ideal: 74, max: 116)
      }
      .overlay {
        if items.isEmpty {
          if s.searching {
            ProgressView("Searching…")
          } else {
            EmptyLibrary().background(Color.parchment)
          }
        }
      }
      .scrollContentBackground(.hidden)
      .alternatingRowBackgrounds(appearance == .light ? .disabled : .enabled)
      .background(Color.parchment)
      .contextMenu(forSelectionType: UUID.self) { ids in
        if !ids.isEmpty { PaperMenu(ids: ids) }
      } primaryAction: { ids in
        if let id = ids.first, let p = s.papers[id] {
          if p.file.isEmpty { s.panel = .edit(p) } else { s.openPDF(p) }
        }
      }
      .onDeleteCommand {
        s.update(s.selection) { $0.trashed = s.source != .trash }
        s.selection = []
      }
      .onChange(of: s.source) { _, _ in if !sort.isEmpty { sort = [] } }
      .onChange(of: s.filter.query) { _, _ in if !sort.isEmpty { sort = [] } }
      .onChange(of: s.filter.scope) { _, _ in if !sort.isEmpty { sort = [] } }
    }
  }
}
private struct SearchContext: View {
  let hit: SearchHit
  let selected: Bool

  var body: some View {
    let title = hit.source == "Title"
    let label = title ? "Title match" : hit.source
    HStack(spacing: 5) {
      Text(label).fontWeight(.semibold).foregroundStyle(selected ? Color.primary : Color.pine)
        .layoutPriority(1)
      if !hit.source.hasPrefix("Title") {
        Text(excerpt).foregroundStyle(selected ? Color.primary : Color.mutedInk)
      }
    }
    .font(.caption).lineLimit(1)
    .help(hit.source + " · " + hit.excerpt)
  }

  private var excerpt: AttributedString {
    var text = AttributedString(hit.excerpt)
    if !hit.matched.isEmpty, let range = text.range(of: hit.matched, options: .caseInsensitive) {
      text[range].font = .caption.bold()
    }
    return text
  }
}

/// Try the full list first, including the exact overflow count in each shorter choice.
private struct PaperTagsCell: View {
  let tags: [String]
  let selected: Bool

  var body: some View {
    ViewThatFits(in: .horizontal) {
      ForEach(tags.indices.reversed(), id: \.self) { last in
        HStack(spacing: 4) {
          ForEach(tags.prefix(last + 1), id: \.self) { tag in
            TagPill(text: tag, selected: selected)
          }
          if last + 1 < tags.count { Text("+\(tags.count-last-1)").font(.caption) }
        }.fixedSize()
      }
      // Keep a long first tag recognizable in a very narrow column.
      HStack(spacing: 3) {
        if let first = tags.first { TagPill(text: first, selected: selected) }
        if tags.count > 1 { Text("+\(tags.count-1)").font(.caption).fixedSize() }
      }
    }
    .help(tags.joined(separator: ", "))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(tags.joined(separator: ", "))
  }
}

private struct PaperIndicators: View {
  @ObservedObject var store: Store
  let id: UUID

  private func description(hasNotes: Bool, highlights: Int) -> String {
    var parts = [String]()
    if hasNotes { parts.append("Has notes") }
    if highlights > 0 {
      parts.append(highlights == 1 ? "1 PDF highlight" : "\(highlights) PDF highlights")
    }
    return parts.joined(separator: ", ")
  }

  var body: some View {
    let selected = store.selection.contains(id)
    let hasNotes = store.papersWithNotes.contains(id)
    let highlights = store.marks[id]?.lazy.filter(\.isHighlight).count ?? 0
    let hint = description(hasNotes: hasNotes, highlights: highlights)
    HStack(spacing: 4) {
      if hasNotes {
        Image(systemName: "note.text")
          .foregroundStyle(selected ? Color.primary : Color.pine)
      }
      if highlights > 0 {
        Image(systemName: "highlighter")
          .foregroundStyle(selected ? Color.primary : Color.amber)
      }
    }
    .font(.system(size: 11, weight: .medium))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(hint)
    .accessibilityHidden(!hasNotes && highlights == 0)
    .help(hint)
  }
}

struct EmptyLibrary: View {
  @EnvironmentObject var s: Store
  var body: some View {
    let empty = s.papers.isEmpty && !s.filter.active && s.source == .all
    VStack(spacing: 15) {
      Spacer()
      if empty {
        ZStack {
          Circle().fill(Color.pine.opacity(0.075)).frame(width: 144, height: 144)
          ForEach(-1...1, id: \.self) { i in
            RoundedRectangle(cornerRadius: 8).fill(
              i == 0 ? Color.pine.opacity(0.7) : Color.pine.opacity(0.28)
            )
            .frame(width: 63, height: 81).rotationEffect(.degrees(Double(i) * 18)).offset(
              x: CGFloat(i) * 23)
          }
          RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)).frame(
            width: 67, height: 88
          )
          .shadow(color: .black.opacity(0.09), radius: 5, y: 3)
          Image(systemName: "tree.fill").font(.system(size: 38)).foregroundStyle(Color.pine)
        }.padding(.bottom, 3)
      } else {
        Image(systemName: s.filter.active ? "magnifyingglass" : "folder").font(.largeTitle)
          .foregroundStyle(.secondary)
      }
      Text(
        empty
          ? "Start your paper library" : s.filter.active ? "No matching papers" : "No papers here"
      ).font(.title2.weight(.semibold))
      if empty {
        Text("Drop PDFs or a BibTeX file here.\nPaperTree keeps a copy in your library.")
          .multilineTextAlignment(.center).foregroundStyle(.secondary).lineSpacing(3)
        HStack(spacing: 12) {
          Button("Choose Library…") { s.chooseLibrary() }
          Button("Import Papers…") { s.browse() }.buttonStyle(.borderedProminent).disabled(
            s.library == nil)
        }.controlSize(.large).padding(.top, 6).disabled(!s.progress.isEmpty)
      } else if s.filter.active {
        if s.filter.scope != .everything && !s.filter.query.clean.isEmpty {
          Button("Search Everything") { s.filter.scope = .everything }
        }
        Button("Clear Filters") { s.filter = Filter() }
      } else if s.source == .untagged {
        Text("All active papers have tags.").foregroundStyle(.secondary)
      } else if s.source != .trash {
        Text("Select papers in All Papers and use the actions menu to organize them.")
          .foregroundStyle(.secondary).multilineTextAlignment(.center)
      }
      Spacer()
    }.padding().frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
  }
}
struct TagPill: View {
  @EnvironmentObject var s: Store
  let text: String
  var selected = false
  var body: some View {
    Text(text).lineLimit(1).font(.caption.weight(.medium)).foregroundStyle(
      selected ? Color.primary : s.color(text)
    )
    .padding(.vertical, 3).padding(.horizontal, 7).background(
      (selected ? Color.primary : s.color(text)).opacity(0.13), in: Capsule())
  }
}
struct PaperMenu: View {
  @EnvironmentObject var s: Store
  @Environment(\.openWindow) var openWindow
  let ids: Set<UUID>
  var body: some View {
    if ids.count == 1, let id = ids.first, let p = s.papers[id], let lib = s.library {
      if let url = lib.pdf(p) {
        Button("Open PDF") { s.openPDF(p) }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        let history = lib.previousPDFs(p.id)
        if FileManager.default.fileExists(atPath: history.path) {
          Button("Show Previous PDFs in Finder") { NSWorkspace.shared.open(history) }
        }
      } else {
        Button("Attach PDF…") { s.browse(attach: id) }
      }
      Button("References and Citations…") { s.panel = .citations(p.id, .references) }
      Button("Open Notes") { openWindow(value: NoteKey(id: id, root: lib.root)) }
      Button("Edit Details…") { s.panel = .edit(p) }
      Button("Copy Citation Key") { s.copy(p.key) }
      Divider()
    } else if ids.count > 1 {
      Button("Open Notes in Tabs") { s.openNotes(ids, using: openWindow) }
        .disabled(s.transferring)
      Divider()
    }
    let favorite = ids.allSatisfy { s.papers[$0]?.favorite == true }
    Button(favorite ? "Remove from Favorites" : "Add to Favorites") {
      s.update(ids) { $0.favorite = !favorite }
    }
    Button("Manage Tags…") {
      s.selection = ids
      s.panel = .tags
    }
    Menu("Collections") {
      ForEach(s.catalog.folders.filter { $0.rule == nil }) { folder in
        Toggle(
          folder.name,
          isOn: Binding(
            get: { ids.allSatisfy { s.papers[$0]?.collections.contains(folder.id) == true } },
            set: { on in
              s.update(ids) { p in
                if on { p.collections.insert(folder.id) } else { p.collections.remove(folder.id) }
              }
            }))
      }
      Button("New Collection…") {
        s.selection = ids
        s.panel = .folder(Folder(""))
      }
    }
    if let f = s.current, f.rule == nil {
      Button("Remove from This Collection") {
        s.update(ids) { $0.collections.remove(f.id) }
        s.selection = []
      }
    }
    Divider()
    Button("Copy BibTeX") {
      s.copy(ids.compactMap { s.papers[$0] }.map(BibTeX.export).joined(separator: "\n"))
    }
    Button("Export BibTeX…") {
      s.selection = ids
      s.export()
    }
    Button("Rename PDFs Using Pattern") {
      s.selection = ids
      s.rename()
    }
    Divider()
    Button(s.source == .trash ? "Restore" : "Move to Trash") {
      s.update(ids) { $0.trashed = s.source != .trash }
      s.selection = []
    }
  }
}
