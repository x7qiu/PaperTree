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
            Text(p.title).fontWeight(p.state == .unread ? .medium : .regular).lineLimit(2).help(
              p.title)
          }.padding(.vertical, 6)
        }.width(min: 150, ideal: 260)
        TableColumn("First Author", value: \.first).width(min: 75, ideal: 118)
        TableColumn("Year", value: \.year).width(min: 42, ideal: 52, max: 80)
        TableColumn("Venue", value: \.venue).width(min: 55, ideal: 95)
        TableColumn("Tags", value: \.tagText) { p in
          HStack(spacing: 4) {
            ForEach(p.tags.prefix(2), id: \.self) {
              TagPill(text: $0, selected: s.selection.contains(p.id))
            }
            if p.tags.count > 2 { Text("+\(p.tags.count-2)").font(.caption) }
          }.help(p.tagText)
        }.width(min: 65, ideal: 130)
        TableColumn("Status", value: \.status) { p in
          Label(p.status, systemImage: p.state.icon).font(.caption).foregroundStyle(
            s.selection.contains(p.id)
              ? Color.primary : (p.state == .finished ? Color.pine : .secondary))
        }.width(min: 58, ideal: 94)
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
    Menu("Reading Status") {
      ForEach(Reading.allCases) { r in Button(r.rawValue) { s.update(ids) { $0.state = r } } }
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

struct Inspector: View {
  @EnvironmentObject var s: Store
  @Environment(\.openWindow) var openWindow
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        if s.selected.count == 1, let p = s.selected.first, let lib = s.library {
          HStack {
            Text("PAPER DETAILS").font(.caption.weight(.semibold)).tracking(1).foregroundStyle(
              .secondary)
            Spacer()
            Button {
              s.update([p.id]) { $0.favorite.toggle() }
            } label: {
              Image(systemName: p.favorite ? "star.fill" : "star").foregroundStyle(
                p.favorite ? Color.orange : .secondary)
            }.buttonStyle(.plain)
            Button("Edit") { s.panel = .edit(p) }.controlSize(.small)
          }
          VStack(alignment: .leading, spacing: 7) {
            Text(p.title).font(.title3.bold()).textSelection(.enabled)
            if !p.authors.isEmpty {
              Text(p.authors).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Text([p.venue, p.year].filter { !$0.isEmpty }.joined(separator: " · ")).font(
              .callout.weight(.medium)
            ).textSelection(.enabled)
          }
          HStack {
            Button {
              if p.file.isEmpty { s.browse(attach: p.id) } else { s.openPDF(p) }
            } label: {
              Label(p.file.isEmpty ? "Attach PDF" : "Open PDF", systemImage: "doc.richtext")
            }.buttonStyle(.borderedProminent)
            Button {
              openWindow(value: NoteKey(id: p.id, root: lib.root))
            } label: {
              Label("Notes", systemImage: "square.and.pencil")
            }
          }.controlSize(.large)
          Picker(
            "Status",
            selection: Binding(
              get: { p.state }, set: { state in s.update([p.id]) { $0.state = state } })
          ) {
            ForEach(Reading.allCases) { r in Text(r.rawValue).tag(r) }
          }
          Divider()
          HStack {
            Text("Tags").font(.headline)
            Spacer()
            Button("Manage") { s.panel = .tags }.buttonStyle(.link)
          }
          if !p.tags.isEmpty {
            LazyVGrid(
              columns: [GridItem(.adaptive(minimum: 85), alignment: .leading)], alignment: .leading
            ) {
              ForEach(p.tags, id: \.self) { t in
                Button {
                  s.source = .tag(t)
                } label: {
                  TagPill(text: t)
                }.buttonStyle(.plain).contextMenu { TagMenu(tag: t) }
              }
            }
          }
          Divider()
          HStack {
            Text(p.key).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            Spacer()
            Button("Copy BibTeX") { s.copy(BibTeX.export(p)) }.controlSize(.small)
          }
          if !p.doi.isEmpty { Text(p.doi).font(.caption).textSelection(.enabled) }
          if !p.abstract.isEmpty {
            Text("Abstract").font(.headline)
            Text(p.abstract).lineSpacing(3).textSelection(.enabled)
          }
          let related = p.related.compactMap { s.papers[$0] }.filter { !$0.trashed }
          if !related.isEmpty {
            Text("Related Papers").font(.headline)
            ForEach(related) { r in
              Button(r.title) {
                s.source = .all
                s.filter = Filter()
                s.selection = [r.id]
              }.buttonStyle(.link)
            }
          }
          if let marks = s.marks[p.id], !marks.isEmpty {
            Divider()
            Text("Annotations · \(marks.count)").font(.headline)
            ForEach(marks.indices, id: \.self) { i in
              VStack(alignment: .leading, spacing: 5) {
                Text("PAGE \(marks[i].page)").font(.caption.bold()).foregroundStyle(.secondary)
                Text(marks[i].text).textSelection(.enabled)
              }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(
                .yellow.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
            }
          }
        } else if !s.selection.isEmpty {
          Text("\(s.selection.count) papers selected").font(.title3.bold())
          Button("Manage Tags…") { s.panel = .tags }
          Menu("More Actions") { PaperMenu(ids: s.selection) }
        }
      }.padding(19).frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}
