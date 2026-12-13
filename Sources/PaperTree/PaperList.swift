import PaperTreeCore
import SwiftUI

struct PaperList: View {
  @EnvironmentObject var s: Store
  @ViewState var sort = [KeyPathComparator<Paper>]()
  var body: some View {
    let papers = s.visible
    if papers.isEmpty {
      EmptyLibrary()
    } else {
      Table(
        sort.isEmpty
          ? (s.source == .recent ? papers : papers.sorted { $0.added > $1.added })
          : papers.sorted(using: sort), selection: $s.selection, sortOrder: $sort
      ) {
        TableColumn("Title", value: \.title) { p in
          HStack(spacing: 7) {
            Image(
              systemName: p.favorite ? "star.fill" : p.file.isEmpty ? "doc.text" : "doc.richtext"
            )
            .foregroundStyle(
              s.selection.contains(p.id) ? Color.primary : (p.favorite ? Color.orange : Color.pine))
            Text(p.title).lineLimit(2).help(p.title)
          }.padding(.vertical, 6)
        }.width(min: 148, ideal: 205)
        TableColumn("First Author", value: \.first).width(min: 75, ideal: 94)
        TableColumn("Year", value: \.year).width(min: 40, ideal: 44, max: 68)
        TableColumn("Venue", value: \.venue).width(min: 55, ideal: 72)
        TableColumn("Tags", value: \.tagText) { p in
          HStack(spacing: 4) {
            ForEach(p.tags.prefix(2), id: \.self) {
              TagPill(text: $0, selected: s.selection.contains(p.id))
            }
            if p.tags.count > 2 { Text("+\(p.tags.count-2)").font(.caption) }
          }.help(p.tagText)
        }.width(min: 65, ideal: 88)
        TableColumn("Marks") { p in
          PaperIndicators(id: p.id)
        }.width(min: 46, ideal: 48, max: 60)
      }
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
      .onChange(of: s.source) { _, _ in sort = [] }
    }
  }
}
private struct PaperIndicators: View {
  @EnvironmentObject private var store: Store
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
    HStack(spacing: 8) {
      Image(systemName: "note.text")
        .foregroundStyle(selected ? Color.primary : Color.pine)
        .opacity(hasNotes ? 1 : 0)
      Image(systemName: "highlighter")
        .foregroundStyle(selected ? Color.primary : Color.orange)
        .opacity(highlights > 0 ? 1 : 0)
    }
    .font(.system(size: 13, weight: .medium))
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
        Button("Clear Filters") { s.filter = Filter() }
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
      } else {
        Button("Attach PDF…") { s.browse(attach: id) }
      }
      Button("Open Notes") { openWindow(value: NoteKey(id: id, root: lib.root)) }
      Button("Edit Details…") { s.panel = .edit(p) }
      Button("Copy Citation Key") { s.copy(p.key) }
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
