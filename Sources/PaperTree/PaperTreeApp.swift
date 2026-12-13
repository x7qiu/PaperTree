import PaperTreeCore
import SwiftUI

extension Color {
  static let pine = Color(
    nsColor: NSColor(name: nil) { appearance in
      if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
        return NSColor(srgbRed: 0.32, green: 0.86, blue: 0.69, alpha: 1)
      }
      return NSColor(srgbRed: 0.025, green: 0.43, blue: 0.32, alpha: 1)
    })
  static let swatches: [Color] = [.pine, .indigo, .orange, .pink, .blue, .purple, .teal, .brown]
}
extension Store {
  func color(_ tag: String) -> Color {
    let slot = catalog.colorSlot(for: tag)
    return Color.swatches[max(0, slot) % Color.swatches.count]
  }
}
struct NoteKey: Codable, Hashable {
  let id: UUID
  let root: URL
}

@main struct PaperTreeApp: App {
  @StateObject private var store = Store()
  @Environment(\.openWindow) private var openWindow
  var body: some Scene {
    Window("PaperTree", id: "main") {
      LibraryView().environmentObject(store)
        .frame(minWidth: 880, minHeight: 550)
        .tint(.pine)
    }
    .defaultSize(width: 1240, height: 770)
    .commands {
      CommandGroup(replacing: .newItem) {
        Button("Import PDFs or BibTeX…") { store.browse() }.keyboardShortcut("i")
          .disabled(!store.progress.isEmpty)
        Button("New Collection…") { store.panel = .folder(Folder("")) }.keyboardShortcut(
          "n", modifiers: [.command, .shift])
        Divider()
        Button("Choose Library…") { store.chooseLibrary() }.disabled(!store.progress.isEmpty)
        Button("Export Selected as BibTeX…") { store.export() }.disabled(store.selection.isEmpty)
        Button("Refresh Library and PDF Index") { store.refresh(force: true) }.keyboardShortcut(
          "r", modifiers: [.command, .shift])
      }
      CommandGroup(replacing: .appSettings) {
        Button("Library Settings…") { store.panel = .preferences }.keyboardShortcut(",")
      }
      CommandMenu("Paper") {
        Button("Open PDF") { if let p = store.selected.first { store.openPDF(p) } }
          .keyboardShortcut("o").disabled(store.selected.count != 1)
        Button("Open Notes") {
          if let p = store.selected.first, let lib = store.library {
            openWindow(value: NoteKey(id: p.id, root: lib.root))
          }
        }.keyboardShortcut("n").disabled(store.selected.count != 1)
        Button("Manage Tags…") { store.panel = .tags }.keyboardShortcut("t").disabled(
          store.selection.isEmpty)
        Button("Copy BibTeX") {
          store.copy(store.selected.map(BibTeX.export).joined(separator: "\n"))
        }.keyboardShortcut("c", modifiers: [.shift, .command]).disabled(store.selection.isEmpty)
      }
      SidebarCommands()
    }
    WindowGroup("Notes", for: NoteKey.self) { $key in
      if let key { NoteView(key: key).environmentObject(store).tint(.pine) }
    }.defaultSize(width: 680, height: 740)
  }
}

struct LibraryView: View {
  @EnvironmentObject var s: Store
  @ViewState private var filters = false
  @ViewState private var targeted = false
  @ViewState private var showDetails = true
  @FocusState private var searching: Bool
  var body: some View {
    NavigationSplitView {
      Sidebar().navigationSplitViewColumnWidth(min: 170, ideal: 205, max: 320)
    } detail: {
      VStack(spacing: 0) {
        HStack(spacing: 12) {
          Text(s.title).font(.system(size: 23, weight: .semibold)).lineLimit(1)
          Text("\(s.visible.count)").font(.callout.monospacedDigit().weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8).padding(.vertical, 3).background(.quaternary, in: Capsule())
          Spacer()
          if s.filter.active {
            Button("Clear") { s.filter = Filter() }.buttonStyle(.link)
          }
          Button {
            filters.toggle()
          } label: {
            Label(
              "Filter",
              systemImage: "line.3.horizontal.decrease.circle" + (s.filter.active ? ".fill" : ""))
          }
          .popover(isPresented: $filters) { FilterPopover(show: $filters) }
          if !s.selection.isEmpty {
            Menu {
              PaperMenu(ids: s.selection)
            } label: {
              Image(systemName: "ellipsis.circle")
            }.fixedSize()
          }
        }.padding(.horizontal, 20).padding(.vertical, 15)
        Divider()
        PaperList()
        Divider()
        HStack(spacing: 8) {
          if s.indexing || !s.progress.isEmpty { ProgressView().controlSize(.small) }
          Text(
            !s.progress.isEmpty
              ? s.progress
              : s.indexing
                ? "Indexing PDFs…"
                : s.selection.isEmpty
                  ? "\(s.papers.values.filter{!$0.trashed}.count) papers in library"
                  : "\(s.selection.count) selected")
          Spacer()
          if let lib = s.library {
            Button {
              NSWorkspace.shared.open(lib.root)
            } label: {
              Label(lib.root.lastPathComponent, systemImage: "folder")
            }.buttonStyle(.plain).help(lib.root.path)
          }
        }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 15).padding(.vertical, 8)
      }.background(Color(nsColor: .controlBackgroundColor))
        .overlay {
          if targeted {
            RoundedRectangle(cornerRadius: 10).stroke(Color.pine, lineWidth: 3).allowsHitTesting(
              false)
          }
        }
        .dropDestination(for: URL.self) { urls, _ in
          guard !urls.isEmpty, s.progress.isEmpty else { return false }
          s.load(urls)
          return true
        } isTargeted: {
          targeted = $0
        }
        .inspector(
          isPresented: Binding(
            get: { showDetails && !s.selection.isEmpty }, set: { showDetails = $0 })
        ) {
          Inspector().inspectorColumnWidth(min: 285, ideal: 360, max: 520)
        }
    }
    .navigationTitle("PaperTree")
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button {
          s.browse()
        } label: {
          Label("Import", systemImage: "plus").labelStyle(.titleAndIcon)
        }
        .disabled(!s.progress.isEmpty || s.library == nil).help("Import PDFs or BibTeX (⌘I)")
      }
      ToolbarItem(placement: .primaryAction) {
        HStack(spacing: 6) {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField("Search papers and notes", text: $s.filter.query).textFieldStyle(.plain)
            .focused($searching)
          if !s.filter.query.isEmpty {
            Button {
              s.filter.query = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
            }.buttonStyle(.plain)
          }
        }.padding(.horizontal, 8).padding(.vertical, 5).frame(width: 234).background(
          .quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
      }
      ToolbarItem {
        Button {
          showDetails.toggle()
        } label: {
          Label("Inspector", systemImage: "sidebar.right")
        }.disabled(s.selection.isEmpty)
      }
    }
    .background(Button("") { searching = true }.keyboardShortcut("f").hidden())
    .onChange(of: s.selection) { _, ids in
      if ids.count == 1 { showDetails = true }
    }
    .onChange(of: s.source) { previous, _ in
      // A global rename or removal follows the tag while keeping other filters.
      if case .tag(let name) = previous, !s.tags.contains(name) {
        s.selection.formIntersection(Set(s.visible.map(\.id)))
        return
      }
      s.filter = Filter()
      s.selection.formIntersection(Set(s.visible.map(\.id)))
    }
    .onChange(of: s.filter) { _, _ in s.selection.formIntersection(Set(s.visible.map(\.id))) }
    .onChange(of: s.papers) { _, _ in
      if !s.selection.isEmpty { s.selection.formIntersection(Set(s.visible.map(\.id))) }
    }
    .sheet(item: $s.panel) { panel in
      switch panel {
      case .edit(let p): EditPaper(original: p)
      case .folder(let f): FolderEditor(original: f)
      case .tags: TagEditor()
      case .libraryTag(let tag, let deleting): LibraryTagEditor(tag: tag, deleting: deleting)
      case .preferences: Preferences()
      }
    }
    .alert(
      "PaperTree",
      isPresented: Binding(get: { s.message != nil }, set: { if !$0 { s.message = nil } })
    ) {
      Button("OK") { s.message = nil }
    } message: {
      Text(s.message ?? "")
    }
    .task {
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(5))
        if !Task.isCancelled { s.refresh() }
      }
    }
  }
}

struct Sidebar: View {
  @EnvironmentObject var s: Store
  func item(_ source: Source, _ icon: String) -> some View {
    Label(source.fixedTitle, systemImage: icon).tag(source)
  }
  var body: some View {
    List(selection: $s.source) {
      Section("Library") {
        item(.all, "books.vertical")
        item(.favorites, "star")
        item(.added, "calendar.badge.plus")
        item(.recent, "clock")
        item(.trash, "trash")
      }
      Section {
        FolderTree(parent: nil)
      } header: {
        header("Collections", smart: false)
      }
      Section {
        ForEach(s.catalog.folders.filter { $0.rule != nil }) { folder in
          Label(folder.name, systemImage: "folder.badge.gearshape").tag(Source.folder(folder.id))
            .contextMenu { FolderActions(folder: folder) }
        }
      } header: {
        header("Smart Collections", smart: true)
      }
      Section("Tags") {
        if s.tags.isEmpty { Text("No tags yet").font(.caption).foregroundStyle(.secondary) }
        ForEach(s.tags, id: \.self) { tag in
          Label {
            Text(tag)
          } icon: {
            Circle().fill(s.color(tag)).frame(width: 9, height: 9)
          }
          .tag(Source.tag(tag)).contextMenu { TagMenu(tag: tag) }
        }
      }
    }.listStyle(.sidebar)
      .safeAreaInset(edge: .bottom) {
        HStack {
          Button {
            s.panel = .preferences
          } label: {
            Label("Library Settings", systemImage: "gearshape")
          }.buttonStyle(.plain)
          Spacer()
          Menu {
            Button("New Collection…") { s.panel = .folder(Folder("")) }
            Button("New Smart Collection…") { s.panel = .folder(Folder("", rule: s.filter)) }
          } label: {
            Image(systemName: "plus")
          }.menuStyle(.borderlessButton).fixedSize()
        }.font(.callout).foregroundStyle(.secondary).padding(12)
      }
  }
  func header(_ name: String, smart: Bool) -> some View {
    HStack {
      Text(name)
      Spacer()
      Button {
        s.panel = .folder(Folder("", rule: smart ? s.filter : nil))
      } label: {
        Image(systemName: "plus")
      }.buttonStyle(.plain)
    }
  }
}
struct FolderTree: View {
  @EnvironmentObject var s: Store
  let parent: UUID?
  var body: some View {
    ForEach(s.catalog.folders.filter { $0.parent == parent && $0.rule == nil }) { f in
      if s.catalog.folders.contains(where: { $0.parent == f.id }) {
        DisclosureGroup {
          AnyView(FolderTree(parent: f.id))
        } label: {
          Label(f.name, systemImage: "folder")
        }
        .tag(Source.folder(f.id)).contextMenu { FolderActions(folder: f) }
      } else {
        Label(f.name, systemImage: "folder").tag(Source.folder(f.id)).contextMenu {
          FolderActions(folder: f)
        }
      }
    }
  }
}
struct FolderActions: View {
  @EnvironmentObject var s: Store
  let folder: Folder
  var body: some View {
    Button("Edit Collection…") { s.panel = .folder(folder) }
    if folder.rule == nil {
      Button("New Subcollection…") { s.panel = .folder(Folder("", parent: folder.id)) }
    }
    Button("Remove Collection, Keep Papers", role: .destructive) {
      s.configure { catalog in
        catalog.folders.removeAll { $0.id == folder.id }
        for i in catalog.folders.indices where catalog.folders[i].parent == folder.id {
          catalog.folders[i].parent = folder.parent
        }
      }
      if s.source == .folder(folder.id) { s.source = .all }
    }
  }
}
struct TagMenu: View {
  @EnvironmentObject var s: Store
  let tag: String
  var body: some View {
    Button("Rename Tag…") { s.panel = .libraryTag(tag, deleting: false) }
      .disabled(!s.progress.isEmpty)
    Button("Delete Tag…", role: .destructive) { s.panel = .libraryTag(tag, deleting: true) }
      .disabled(!s.progress.isEmpty)
    Divider()
    Menu("Tag Color") {
      ForEach(0..<Color.swatches.count, id: \.self) { i in
        Button(["Pine", "Indigo", "Orange", "Pink", "Blue", "Purple", "Teal", "Brown"][i]) {
          s.configure { $0.colors[tag.canonical] = i }
        }
      }
    }
  }
}

// Use the property wrapper even with SDKs that also expose an @State macro.
// The standalone Command Line Tools do not ship the SwiftUI macro plug-in.
typealias ViewState<Value> = SwiftUI.State<Value>
