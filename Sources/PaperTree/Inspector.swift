import PaperTreeCore
import SwiftUI

struct Inspector: View {
  @EnvironmentObject var s: Store

  var body: some View {
    if s.selection.count == 1, let paper = s.selected.first, let library = s.library {
      PaperDetails(paper: paper, library: library)
        .id(NoteKey(id: paper.id, root: library.root))
    } else if !s.selection.isEmpty {
      VStack(alignment: .leading, spacing: 16) {
        Text("\(s.selection.count) papers selected").font(.title3.bold())
        Button("Manage Tags…") { s.panel = .tags }
        Menu("More Actions") { PaperMenu(ids: s.selection) }
      }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }
}

private struct PaperDetails: View {
  @EnvironmentObject var s: Store
  @Environment(\.openWindow) private var openWindow
  let paper: Paper
  let library: Library
  @ViewState private var detected = ""
  @ViewState private var notes = ""
  @ViewState private var looking = false
  @ViewState private var editing = false
  @ViewState private var expandedAuthors = false
  @ViewState private var copied = false

  private var abstract: String { paper.abstract.clean.isEmpty ? detected : paper.abstract.clean }
  private var noteKey: NoteKey { NoteKey(id: paper.id, root: library.root) }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text("PAPER DETAILS").font(.caption.weight(.semibold)).tracking(1)
          .foregroundStyle(Color.mutedInk)
        Spacer()
        Button {
          s.update([paper.id]) { $0.favorite.toggle() }
        } label: {
          Image(systemName: paper.favorite ? "star.fill" : "star")
            .foregroundStyle(paper.favorite ? Color.amber : Color.mutedInk)
        }.buttonStyle(.plain).help(paper.favorite ? "Remove from Favorites" : "Add to Favorites")
        Button("Edit") { s.panel = .edit(paper) }.buttonStyle(.plain).foregroundStyle(Color.pine)
        Menu {
          PaperMenu(ids: [paper.id])
        } label: {
          Label("More actions", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      }.padding(.horizontal, 18).padding(.vertical, 12)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          heading
          actions
          CitationLinks(paper: paper)
          backlinks
          Divider()
          abstractSection
          Divider()
          organization
          if !notes.isEmpty {
            Divider()
            HStack {
              Text("My Notes").font(.headline)
              Spacer()
              Button("Open Notes") { openWindow(value: noteKey) }.buttonStyle(.plain)
                .foregroundStyle(Color.pine)
            }
            Text(verbatim: notes).lineLimit(4).lineSpacing(2).foregroundStyle(Color.mutedInk)
          }
          Divider()
          references
          annotations
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .foregroundStyle(Color.forestInk)
    .task(id: s.detailStamp(paper.id)) { await loadPreview() }
    .sheet(isPresented: $editing) {
      AbstractEditor(paper: paper, initial: abstract)
    }
  }

  @ViewBuilder private var backlinks: some View {
    let links = s.noteBacklinks(to: paper.id)
    if !links.isEmpty {
      let groups = Dictionary(grouping: links, by: \.source)
      let sources = groups.keys.compactMap { s.papers[$0] }.sorted {
        $0.title.localizedStandardCompare($1.title) == .orderedAscending
      }
      Divider()
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text("Referenced in Notes").font(.headline)
          Spacer()
          Text(links.count.formatted()).font(.callout.monospacedDigit()).foregroundStyle(Color.pine)
        }
        ForEach(sources) { source in
          Text(verbatim: source.title).font(.callout.weight(.semibold)).lineLimit(2)
          ForEach(groups[source.id] ?? []) { link in
            Button {
              let key = NoteKey(id: source.id, root: library.root)
              s.noteJump = Store.NoteJump(key: key, link: link)
              openWindow(value: key)
            } label: {
              VStack(alignment: .leading, spacing: 5) {
                HStack {
                  Text(verbatim: link.heading.isEmpty ? "Line \(link.firstLine)" : link.heading)
                    .lineLimit(1)
                  Spacer()
                  Image(systemName: "arrow.up.right")
                }.font(.caption.weight(.semibold)).foregroundStyle(Color.pine)
                Text(verbatim: link.excerpt).font(.callout).foregroundStyle(Color.mutedInk)
                  .lineLimit(4).multilineTextAlignment(.leading)
              }
              .padding(10).background(Color.pine.opacity(0.065), in: RoundedRectangle(cornerRadius: 8))
              .contentShape(Rectangle())
            }.buttonStyle(.plain).help("Open this paragraph in \(source.title)")
          }
        }
      }
    }
  }

  private var heading: some View {
    VStack(alignment: .leading, spacing: 8) {
      let publication = [s.overview.venue(for: paper), paper.year].filter { !$0.clean.isEmpty }
        .joined(
          separator: "  ·  ")
      if !publication.isEmpty {
        Text(publication).font(.callout.weight(.semibold)).foregroundStyle(Color.pine).help(
          paper.venue
        )
        .textSelection(.enabled)
      }
      Text(paper.title).font(.system(size: 19, weight: .semibold)).foregroundStyle(Color.forestInk)
        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
      let authors = paper.authors.components(separatedBy: ";").map(\.clean).filter { !$0.isEmpty }
      if !authors.isEmpty {
        Text((expandedAuthors ? authors : Array(authors.prefix(3))).joined(separator: ", "))
          .foregroundStyle(Color.mutedInk).textSelection(.enabled)
        if authors.count > 3 {
          Button(expandedAuthors ? "Show fewer" : "Show all \(authors.count) authors") {
            expandedAuthors.toggle()
          }.buttonStyle(.plain).foregroundStyle(Color.pine).font(.callout)
        }
      }
    }
  }

  private var actions: some View {
    HStack {
      Button {
        if paper.file.isEmpty { s.browse(attach: paper.id) } else { s.openPDF(paper) }
      } label: {
        Label(paper.file.isEmpty ? "Attach PDF" : "Open PDF", systemImage: "doc.richtext")
          .frame(maxWidth: .infinity)
      }.buttonStyle(LibraryButtonStyle(prominent: true))
      Button {
        openWindow(value: noteKey)
      } label: {
        Label("My Notes", systemImage: "square.and.pencil").frame(maxWidth: .infinity)
      }.buttonStyle(LibraryButtonStyle()).help("Open this paper’s notes in a separate window (⌘N)")
    }.controlSize(.large)
  }

  private var abstractSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Text("Abstract").font(.headline)
        if paper.abstract.clean.isEmpty && !detected.isEmpty {
          Text("From PDF").font(.caption).foregroundStyle(Color.mutedInk)
        }
        Spacer()
        if !abstract.isEmpty {
          Button {
            s.copy(abstract)
            copied = true
          } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc").foregroundStyle(Color.pine)
          }.buttonStyle(.plain).help("Copy abstract")
            .task(id: copied) {
              if copied {
                try? await Task.sleep(for: .seconds(1.5))
                if !Task.isCancelled { copied = false }
              }
            }
        }
        Button(abstract.isEmpty ? "Add…" : "Edit…") { editing = true }.buttonStyle(.plain)
          .foregroundStyle(Color.pine)
      }
      if !abstract.isEmpty {
        Text(verbatim: abstract).font(.system(size: 14)).lineSpacing(4)
          .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
      } else if looking {
        HStack {
          ProgressView().controlSize(.small)
          Text("Reading PDF…")
        }.foregroundStyle(Color.mutedInk)
      } else {
        Text(
          paper.file.isEmpty
            ? "No abstract saved. Attach a PDF or add an abstract."
            : "No abstract found in the PDF. You can add one manually."
        )
        .foregroundStyle(Color.mutedInk).fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private var organization: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Tags").font(.headline)
        Spacer()
        Button(paper.tags.isEmpty ? "Add Tags" : "Manage") { s.panel = .tags }.buttonStyle(.plain)
          .foregroundStyle(Color.pine)
      }
      if !paper.tags.isEmpty {
        TagFlow(spacing: 6) {
          ForEach(paper.displayTags, id: \.self) { tag in
            Button {
              s.source = .tag(tag)
            } label: {
              TagPill(text: tag)
            }
            .buttonStyle(.plain).help(tag).contextMenu { TagMenu(tag: tag) }
          }
        }
      }
      let folders = s.catalog.folders.filter { paper.collections.contains($0.id) }
      if !folders.isEmpty {
        Text("Collections").font(.headline)
        ForEach(folders) { f in
          Button(f.name) { s.source = .folder(f.id) }.buttonStyle(.plain).foregroundStyle(
            Color.pine)
        }
      }
    }
  }

  private var references: some View {
    VStack(alignment: .leading, spacing: 11) {
      HStack {
        Text("Citation").font(.headline)
        Spacer()
        Button("Copy BibTeX") { s.copy(BibTeX.export(paper)) }.controlSize(.small)
      }
      if !paper.key.isEmpty {
        HStack {
          Text(paper.key).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
          Button {
            s.copy(paper.key)
          } label: {
            Image(systemName: "doc.on.doc").foregroundStyle(Color.pine)
          }
          .buttonStyle(.plain).help("Copy citation key")
        }
      }
      let doi = Metadata.identifiers(paper.doi).0
      if !doi.isEmpty, let base = URL(string: "https://doi.org/") {
        Link("DOI  ·  " + doi, destination: base.appendingPathComponent(doi))
      }
      if !paper.arxiv.isEmpty, let base = URL(string: "https://arxiv.org/abs/") {
        Link("arXiv  ·  " + paper.arxiv, destination: base.appendingPathComponent(paper.arxiv))
      }
      let related = paper.related.compactMap { s.papers[$0] }.filter { !$0.trashed }
      if !related.isEmpty {
        Text("Related Papers").font(.headline)
        ForEach(related) { r in
          Button(r.title) {
            s.source = .all
            s.filter = Filter()
            s.selection = [r.id]
          }.buttonStyle(.plain).foregroundStyle(Color.pine)
        }
      }
      Text("Added " + paper.added.formatted(date: .abbreviated, time: .omitted))
        .font(.caption).foregroundStyle(Color.mutedInk)
    }
  }

  @ViewBuilder private var annotations: some View {
    if let marks = s.marks[paper.id], !marks.isEmpty {
      Divider()
      DisclosureGroup("Annotations · \(marks.count)") {
        LazyVStack(alignment: .leading, spacing: 8) {
          ForEach(marks.indices, id: \.self) { i in
            VStack(alignment: .leading, spacing: 5) {
              Text("PAGE \(marks[i].page)").font(.caption.bold()).foregroundStyle(Color.mutedInk)
              Text(marks[i].text.isEmpty ? "Highlight without selectable text" : marks[i].text)
                .textSelection(.enabled)
            }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
              .background(.yellow.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
          }
        }
      }
    }
  }

  private func loadPreview() async {
    guard !Task.isCancelled else { return }
    let preview = s.preview(paper.id)
    notes = preview.notes.clean
    detected = ""
    looking = false
    guard paper.abstract.clean.isEmpty, let url = library.pdf(paper) else { return }
    if let result = PaperAbstract.extract(from: preview.body),
      !PaperAbstract.mayHaveMixedColumns(result)
    {
      detected = result
      return
    }
    looking = true
    let read = Task.detached(priority: .userInitiated) { PaperAbstract.readPDF(at: url) }
    let result = await withTaskCancellationHandler {
      await read.value
    } onCancel: {
      read.cancel()
    }
    guard !Task.isCancelled else { return }
    detected = result ?? ""
    looking = false
  }
}

private struct AbstractEditor: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) private var dismiss
  @ViewState private var paper: Paper
  @ViewState private var draft: String
  @ViewState private var busy = false
  @ViewState private var message = ""

  init(paper: Paper, initial: String) {
    _paper = State(initialValue: paper)
    _draft = State(initialValue: initial)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Abstract").font(.title2.bold())
      Text(paper.title).lineLimit(2).foregroundStyle(Color.mutedInk)
      TextEditor(text: $draft).font(.body).lineSpacing(3).padding(8)
        .background(Color.paperField, in: RoundedRectangle(cornerRadius: 8))
        .disabled(busy)
      if !message.isEmpty { Text(message).foregroundStyle(.orange) }
      HStack {
        if !paper.doi.clean.isEmpty || !paper.arxiv.clean.isEmpty {
          Button("Look Up Online") {
            busy = true
            message = ""
            Task {
              do {
                let value = try await Metadata.fetch(paper).abstract.clean
                if value.isEmpty {
                  message = "No abstract was returned for this identifier."
                } else {
                  draft = value
                }
              } catch { message = error.localizedDescription }
              busy = false
            }
          }.disabled(busy || !draft.clean.isEmpty)
            .help("Look up an empty abstract using the DOI or arXiv ID.")
          if busy { ProgressView().controlSize(.small) }
        }
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Save") {
          guard var current = s.papers[paper.id], current.abstract == paper.abstract else {
            message = "The abstract changed. Reopen the editor to review it."
            return
          }
          current.abstract = draft.clean
          if s.save(current) { dismiss() } else { message = s.message ?? "Could not save." }
        }.keyboardShortcut(.defaultAction).disabled(busy || draft.clean == paper.abstract.clean)
      }
    }.padding(20).frame(width: 530, height: 440)
  }
}
