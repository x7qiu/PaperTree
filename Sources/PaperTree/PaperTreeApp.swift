import PaperTreeCore
import SwiftUI

extension Color {
  // Resolve against the effective appearance of each PaperTree window.
  private static func adaptive(_ hex: Int, dark: NSColor) -> Color {
    let light = NSColor(
      srgbRed: CGFloat((hex >> 16) & 255) / 255,
      green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    return Color(
      nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
      })
  }

  static let pine = adaptive(
    0x296449, dark: NSColor(srgbRed: 0.32, green: 0.86, blue: 0.69, alpha: 1))
  static let forestInk = adaptive(0x213C2C, dark: NSColor(white: 0.93, alpha: 1))
  static let mutedInk = adaptive(0x516852, dark: NSColor(white: 0.72, alpha: 1))
  static let sage = adaptive(0xE5EDDC, dark: .windowBackgroundColor)
  static let parchment = adaptive(0xFCFAF2, dark: .controlBackgroundColor)
  static let paperPanel = adaptive(0xF5F6EA, dark: .windowBackgroundColor)
  static let paperField = adaptive(0xFFFEF8, dark: .textBackgroundColor)
  static let amber = adaptive(0xAE610E, dark: .systemOrange)
  static let swatches: [Color] = [
    .pine, adaptive(0x5751A5, dark: .systemIndigo), .amber,
    adaptive(0xAF385D, dark: .systemPink), adaptive(0x2C638B, dark: .systemBlue),
    adaptive(0x7C5190, dark: .systemPurple), adaptive(0x236C70, dark: .systemTeal),
    adaptive(0x805834, dark: .systemBrown),
  ]
}
struct LibraryButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  @Environment(\.colorScheme) private var scheme
  var prominent = false

  func makeBody(configuration: Configuration) -> some View {
    let contrast = scheme == .dark ? Color.black : Color.white
    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
    return configuration.label
      .font(.callout.weight(.medium))
      .lineLimit(1)
      .padding(.horizontal, 10).frame(height: 29)
      .foregroundStyle(prominent ? contrast : Color.pine)
      .background(prominent ? Color.pine : Color.pine.opacity(0.08), in: shape)
      .overlay { shape.stroke(Color.pine.opacity(prominent ? 0 : 0.20), lineWidth: 1) }
      .contentShape(shape)
      .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.7 : 1)
  }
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

extension Store {
  func openNotes(_ ids: Set<UUID>, using openWindow: OpenWindowAction) {
    guard let library, !transferring else { return }
    let selection = ids.compactMap { papers[$0] }.sorted {
      $0.title.localizedStandardCompare($1.title) == .orderedAscending
    }
    for paper in selection {
      openWindow(value: NoteKey(id: paper.id, root: library.root))
    }
  }
}

@main struct PaperTreeApp: App {
  @StateObject private var store = Store()
  @AppStorage("appearance") private var appearance: AppAppearance = .system
  @Environment(\.openWindow) private var openWindow
  var body: some Scene {
    Window("PaperTree", id: "main") {
      LibraryView().environmentObject(store)
        .frame(minWidth: 880, minHeight: 550)
        .tint(.pine)
    }
    .windowToolbarStyle(.unifiedCompact)
    .defaultSize(width: 1240, height: 770)
    .onChange(of: appearance, initial: true) { _, value in
      NSApplication.shared.appearance = value.override
    }
    .commands {
      CommandGroup(replacing: .newItem) {
        Button("Import PDFs or BibTeX…") { store.browse() }.keyboardShortcut("i")
          .disabled(!store.progress.isEmpty)
        Button("New Collection…") { store.panel = .folder(Folder("")) }.disabled(store.transferring)
          .keyboardShortcut(
            "n", modifiers: [.command, .shift])
        Divider()
        Button("Choose Library…") { store.chooseLibrary() }.disabled(!store.progress.isEmpty)
        Button("Manage Venues…") { store.panel = .venues }.disabled(store.transferring)
        Button("Library Settings…") { store.panel = .preferences }.disabled(store.transferring)
        Button("Export Selected as BibTeX…") { store.export() }.disabled(
          store.transferring || store.selection.isEmpty)
        Button(store.updatingCounts ? "Stop Citation Refresh" : "Refresh Citations") {
          if store.updatingCounts { store.cancelCounts() } else { store.refreshCounts() }
        }.disabled(!store.updatingCounts && store.activePapers.isEmpty)
        Button("Refresh Library and PDF Index") { store.refresh(force: true) }.keyboardShortcut(
          "r", modifiers: [.command, .shift])
      }
      CommandGroup(after: .toolbar) {
        Menu("Appearance") {
          Picker("Appearance", selection: $appearance) {
            ForEach(AppAppearance.allCases, id: \.self) { mode in
              Text(mode.label).tag(mode)
            }
          }.pickerStyle(.inline)
        }
      }
      CommandMenu("Paper") {
        Button("Open PDF") { if let p = store.selected.first { store.openPDF(p) } }
          .keyboardShortcut("o").disabled(store.selected.count != 1)
        Button(store.selection.count > 1 ? "Open Notes in Tabs" : "Open Notes") {
          store.openNotes(store.selection, using: openWindow)
        }.keyboardShortcut("n").disabled(store.selection.isEmpty || store.transferring)
        Button("References and Citations…") {
          if let id = store.selection.first { store.panel = .citations(id, .references) }
        }.keyboardShortcut("r", modifiers: [.command, .option]).disabled(
          store.transferring || store.selection.count != 1)
        Button("Manage Tags…") { store.panel = .tags }.keyboardShortcut("t").disabled(
          store.selection.isEmpty)
        Button("Copy BibTeX") {
          store.copy(store.selected.map(BibTeX.export).joined(separator: "\n"))
        }.keyboardShortcut("c", modifiers: [.shift, .command]).disabled(
          store.transferring || store.selection.isEmpty)
      }
      SidebarCommands()
    }
    Settings {
      AppPreferences(selection: $appearance).tint(.pine)
    }
    WindowGroup("Notes", for: NoteKey.self) { $key in
      if let key { NoteView(key: key).environmentObject(store).tint(.pine) }
    }.defaultSize(width: 680, height: 740)
  }
}

private struct SearchScopeMenu: View {
  @Binding var scope: SearchScope
  let compact: Bool
  var body: some View {
    Menu {
      Picker("Search in", selection: $scope) {
        ForEach(SearchScope.allCases, id: \.self) { item in
          Text(item.rawValue).tag(item)
        }
      }.pickerStyle(.inline)
      Divider()
      Text("Try “packet processing” or author:Smith")
    } label: {
      if compact {
        Image(systemName: "magnifyingglass")
      } else {
        Label(scope.rawValue, systemImage: "magnifyingglass")
      }
    }
    .menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize()
    .font(.callout.weight(.medium))
    .padding(.horizontal, 4).padding(.vertical, 2)
    .background(
      Color.pine.opacity(scope == .everything ? 0 : 0.11), in: RoundedRectangle(cornerRadius: 5)
    )
    .accessibilityLabel("Search in " + scope.rawValue)
    .help("Search in " + scope.rawValue)
  }
}

struct LibraryView: View {
  @EnvironmentObject var s: Store
  @ViewState private var filters = false
  @ViewState private var targeted = false
  @ViewState private var showDetails = true
  @ViewState private var tagDropZone = SidebarDropZone()
  @FocusState private var searching: Bool

  private var libraryHeader: some View {
    GeometryReader { width in
      VStack(spacing: 12) {
        HStack(spacing: 9) {
          Text(s.title).font(.system(size: 22, weight: .semibold)).foregroundStyle(Color.forestInk)
            .lineLimit(1).truncationMode(.tail).help(s.title)
          Text(s.visible.count.formatted()).font(.callout.monospacedDigit().weight(.medium))
            .foregroundStyle(Color.pine).padding(.horizontal, 8).padding(.vertical, 3)
            .background(Color.pine.opacity(0.10), in: Capsule()).fixedSize()
          Spacer(minLength: 0)
          if width.size.width >= 460 {
            libraryActions.labelStyle(.titleAndIcon).fixedSize()
          } else {
            libraryActions.labelStyle(.iconOnly).fixedSize()
          }
        }
        HStack(spacing: 9) {
          HStack(spacing: 7) {
            SearchScopeMenu(scope: $s.filter.scope, compact: width.size.width < 600)
            Divider().frame(height: 16)
            TextField(
              s.filter.scope == .everything
                ? (width.size.width < 445 ? "Search" : "Search papers and notes")
                : "Search " + s.filter.scope.rawValue.lowercased(), text: $s.filter.query
            )
            .textFieldStyle(.plain).foregroundStyle(Color.forestInk).focused($searching)
            .help(
              "Use quotes for a phrase or narrow a term with title:, author:, tag:, year: or venue:."
            )
            if s.searching { ProgressView().controlSize(.mini) }
            if !s.filter.query.isEmpty {
              Button {
                s.filter.query = ""
              } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
              }.buttonStyle(.plain).help("Clear search")
            }
          }
          .padding(.horizontal, 10).frame(height: 30)
          .background(Color.paperField, in: RoundedRectangle(cornerRadius: 8))
          .overlay {
            RoundedRectangle(cornerRadius: 8).stroke(
              Color.pine.opacity(searching ? 0.7 : 0.22), lineWidth: 1)
          }
          if !s.filter.tags.clean.isEmpty || !s.filter.venue.clean.isEmpty
            || !s.filter.from.clean.isEmpty || !s.filter.to.clean.isEmpty
          {
            Button {
              s.filter = Filter()
            } label: {
              Label("Clear filters", systemImage: "xmark.circle").labelStyle(.iconOnly)
            }.help("Clear all filters")
          }
          Button {
            filters.toggle()
          } label: {
            Label(
              "Filter",
              systemImage: "line.3.horizontal.decrease.circle" + (s.filter.active ? ".fill" : "")
            )
            .labelStyle(.titleAndIcon).fixedSize()
          }.popover(isPresented: $filters) { FilterPopover(show: $filters) }
          if !s.selection.isEmpty {
            Menu {
              PaperMenu(ids: s.selection)
            } label: {
              Label("Paper actions", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
          }
          Button {
            showDetails.toggle()
          } label: {
            Label("Inspector", systemImage: "sidebar.right").labelStyle(.iconOnly)
          }.disabled(s.selection.isEmpty).help("Toggle paper details")
        }.buttonStyle(.plain).foregroundStyle(Color.pine)
      }
      .padding(.horizontal, 16).frame(maxHeight: .infinity)
    }.frame(height: 94)
      .background(Color.paperPanel)
  }

  private var libraryActions: some View {
    HStack(spacing: 8) {
      CitationRefreshButton().buttonStyle(LibraryButtonStyle())
      Button {
        s.browse()
      } label: {
        Label("Import", systemImage: "plus")
      }
      .buttonStyle(LibraryButtonStyle(prominent: true))
      .disabled(!s.progress.isEmpty || s.library == nil)
      .help("Import PDFs or BibTeX (⌘I)")
    }
  }

  var body: some View {
    NavigationSplitView {
      Sidebar(dropZone: tagDropZone).navigationSplitViewColumnWidth(min: 170, ideal: 205, max: 320)
    } detail: {
      VStack(spacing: 0) {
        libraryHeader
        Divider()
        if s.source == .mostCited || s.updatingCounts || !s.citationNotice.isEmpty {
          CitationSummaryBar()
          Divider()
        }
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
      }.background(Color.parchment)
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
          Inspector().background(Color.paperPanel).inspectorColumnWidth(
            min: 285, ideal: 360, max: 520)
        }
    }
    .background(LibraryDrag(store: s, dropZone: tagDropZone))
    .navigationTitle("PaperTree")
    .background(Button("") { searching = true }.keyboardShortcut("f").hidden())
    .onChange(of: s.selection) { _, ids in
      if ids.count == 1 { showDetails = true }
    }
    .onChange(of: s.source) { _, _ in
      if !s.selection.isEmpty { s.selection.formIntersection(Set(s.visible.map(\.id))) }
    }
    .onChange(of: s.filter) { _, _ in
      if !s.searching && !s.selection.isEmpty {
        s.selection.formIntersection(Set(s.visible.map(\.id)))
      }
    }
    .onChange(of: s.catalog.tagNodes) { _, _ in
      if case .tag = s.source { s.selection.formIntersection(Set(s.visible.map(\.id))) }
    }
    .onChange(of: s.papers) { _, _ in
      if !s.selection.isEmpty { s.selection.formIntersection(Set(s.visible.map(\.id))) }
    }
    .sheet(item: $s.panel) { panel in
      switch panel {
      case .edit(let p): EditPaper(original: p)
      case .folder(let f): FolderEditor(original: f)
      case .tags: TagEditor()
      case .libraryTag(let tag, let deleting): LibraryTagEditor(tag: tag, deleting: deleting)
      case .arrangeTag(let name, let parent): TagPlacement(name: name, parent: parent)
      case .preferences: Preferences()
      case .venues: VenueManager()
      case .citations(let id, let direction): CitationBrowser(id: id, direction: direction)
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
  let dropZone: SidebarDropZone
  @EnvironmentObject var s: Store
  @AppStorage("sidebar.libraryExpanded") private var libraryExpanded = true
  @AppStorage("sidebar.collectionsExpanded") private var collectionsExpanded = true
  @AppStorage("sidebar.smartExpanded") private var smartExpanded = true
  @AppStorage("sidebar.tagsExpanded") private var tagsExpanded = true
  @AppStorage("sidebar.venuesExpanded") private var venuesExpanded = true

  func item(_ source: Source, _ icon: String, count: Int? = nil) -> some View {
    HStack(spacing: 4) {
      Label {
        Text(source.fixedTitle).foregroundStyle(
          s.source == source ? Color.primary : Color.forestInk)
      } icon: {
        Image(systemName: icon).foregroundStyle(s.source == source ? Color.primary : Color.pine)
      }
      if let count {
        Spacer(minLength: 3)
        SidebarCount(count: count)
      }
    }.tag(source)
  }
  var body: some View {
    List(selection: $s.source) {
      Section(isExpanded: $libraryExpanded) {
        item(.all, "books.vertical", count: s.overview.activeCount)
        item(.favorites, "star")
        item(.mostCited, "chart.bar.xaxis")
        item(.added, "calendar.badge.plus")
        item(.recent, "clock")
        item(.untagged, "tag.slash", count: s.overview.untagged.count)
        item(.trash, "trash")
      } header: {
        Text("Library").foregroundStyle(Color.mutedInk)
      }
      Section(isExpanded: $collectionsExpanded) {
        FolderTree(parent: nil)
      } header: {
        header("Collections", smart: false)
      }
      Section(isExpanded: $smartExpanded) {
        ForEach(s.catalog.folders.filter { $0.rule != nil }) { folder in
          Label(folder.name, systemImage: "folder.badge.gearshape").tag(Source.folder(folder.id))
            .contextMenu { FolderActions(folder: folder) }
        }
      } header: {
        header("Smart Collections", smart: true)
      }
      Section(isExpanded: $tagsExpanded) {
        if s.tags.isEmpty { Text("No tags yet").font(.caption).foregroundStyle(.secondary) }
        SidebarTags()
      } header: {
        HStack {
          Text("Tags").foregroundStyle(Color.mutedInk)
          Spacer()
          Button {
            s.panel = .arrangeTag(name: nil, parent: nil)
          } label: {
            Image(systemName: "plus").foregroundStyle(Color.pine)
          }.buttonStyle(.plain).help("New Tag").accessibilityLabel("New Tag")
        }.background(LibraryRowMarker(.tagRoot))
      }
      Section(isExpanded: $venuesExpanded) {
        SidebarVenues()
      } header: {
        HStack {
          Text("Venues").foregroundStyle(Color.mutedInk)
          Spacer()
          Button {
            s.panel = .venues
          } label: {
            Image(systemName: "slider.horizontal.3").foregroundStyle(Color.pine)
          }.buttonStyle(.plain).help("Manage Venues").accessibilityLabel("Manage Venues")
        }
      }
    }.listStyle(.sidebar)
      .scrollContentBackground(.hidden)
      .background(Color.sage)
      .foregroundStyle(Color.forestInk)
      .tint(.pine)
      .safeAreaInset(edge: .bottom, spacing: 0) {
        HStack {
          Button {
            s.panel = .preferences
          } label: {
            Label("Library Settings", systemImage: "gearshape")
          }.buttonStyle(.plain).foregroundStyle(Color.pine)
          Spacer()
          Menu {
            Button("New Collection…") { s.panel = .folder(Folder("")) }
            Button("New Smart Collection…") { s.panel = .folder(Folder("", rule: s.filter)) }
          } label: {
            Image(systemName: "plus")
          }.menuStyle(.borderlessButton).fixedSize()
        }.font(.callout).foregroundStyle(.secondary).padding(12).background(Color.sage)
          .overlay { SidebarDropTarget(zone: dropZone) }
      }
  }
  func header(_ name: String, smart: Bool) -> some View {
    HStack {
      Text(name).foregroundStyle(Color.mutedInk)
      Spacer()
      Button {
        s.panel = .folder(Folder("", rule: smart ? s.filter : nil))
      } label: {
        Image(systemName: "plus").foregroundStyle(Color.pine)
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
            .background(LibraryRowMarker(.collection(f.id)))
        }
        .tag(Source.folder(f.id)).contextMenu { FolderActions(folder: f) }
      } else {
        Label(f.name, systemImage: "folder")
          .background(LibraryRowMarker(.collection(f.id)))
          .tag(Source.folder(f.id)).contextMenu { FolderActions(folder: f) }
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
  var sidebar = false
  var body: some View {
    if sidebar {
      Button("New Subtag…") { s.panel = .arrangeTag(name: nil, parent: tag) }
      Button("Move Tag…") { s.panel = .arrangeTag(name: tag, parent: s.catalog.parentTag(of: tag)) }
      Divider()
    }
    Button("Rename Tag…") { s.panel = .libraryTag(tag, deleting: false) }
      .disabled(!s.progress.isEmpty)
    Button("Delete Tag…", role: .destructive) { s.panel = .libraryTag(tag, deleting: true) }
      .disabled(!s.progress.isEmpty)
    Divider()
    Menu("Tag Color") {
      choice(s.catalog.parentTag(of: tag) == nil ? "Automatic" : "Use Parent Color", slot: nil)
      Divider()
      ForEach(Color.swatches.indices, id: \.self) { i in
        choice(["Pine", "Indigo", "Amber", "Pink", "Blue", "Purple", "Teal", "Brown"][i], slot: i)
      }
    }
  }

  private func choice(_ name: String, slot: Int?) -> some View {
    Button {
      s.configure { $0.colors[tag.canonical] = slot }
    } label: {
      if s.catalog.colors[tag.canonical] == slot {
        Label(name, systemImage: "checkmark")
      } else {
        Text(name)
      }
    }
  }
}

// Use the property wrapper even with SDKs that also expose an @State macro.
// The standalone Command Line Tools do not ship the SwiftUI macro plug-in.
typealias ViewState<Value> = SwiftUI.State<Value>
