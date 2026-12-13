import PaperTreeCore
import SwiftUI

struct Footer: View {
  @Environment(\.dismiss) var dismiss
  var valid = true
  var action: () -> Void
  var body: some View {
    HStack {
      Spacer()
      Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
      Button("Save") {
        action()
        dismiss()
      }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!valid)
    }.padding()
  }
}
struct FilterFields: View {
  @Binding var f: Filter
  var body: some View {
    TextField("Keywords", text: $f.query, prompt: Text("Title, author, PDF or notes"))
    TextField("All tags", text: $f.tags, prompt: Text("Separate with commas"))
      .help("Use double quotes around a tag containing commas.")
    TextField("Any venue", text: $f.venue, prompt: Text("ICML, NeurIPS"))
    LabeledContent("Year") {
      TextField("From", text: $f.from).labelsHidden().frame(width: 74)
      Text("–")
      TextField("To", text: $f.to).labelsHidden().frame(width: 74)
    }
    Picker("Reading status", selection: $f.state) {
      Text("Any").tag(nil as Reading?)
      ForEach(Reading.allCases) { r in Text(r.rawValue).tag(Optional(r)) }
    }
  }
}
struct FilterPopover: View {
  @EnvironmentObject var s: Store
  @Binding var show: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Filter papers").font(.headline)
      Form { FilterFields(f: $s.filter) }.textFieldStyle(.roundedBorder)
      HStack {
        Button("Reset") { s.filter = Filter() }
        Spacer()
        Button("Save as Smart Collection…") {
          show = false
          s.panel = .folder(Folder("", rule: s.filter))
        }
        Button("Done") { show = false }.keyboardShortcut(.defaultAction)
      }
    }.padding(18).frame(width: 380)
  }
}
struct FolderEditor: View {
  @EnvironmentObject var s: Store
  @ViewState var f: Folder
  @ViewState var rule: Filter
  @ViewState var addSelected = false
  init(original: Folder) {
    _f = State(initialValue: original)
    _rule = State(initialValue: original.rule ?? Filter())
  }
  var body: some View {
    VStack(spacing: 0) {
      Form {
        Section(f.rule == nil ? "Collection" : "Smart Collection") {
          TextField("Name", text: $f.name)
          if f.rule != nil {
            FilterFields(f: $rule)
          } else {
            Picker("Parent", selection: $f.parent) {
              Text("Top level").tag(nil as UUID?)
              ForEach(
                s.catalog.folders.filter {
                  $0.rule == nil && !s.catalog.descendants(of: f.id).contains($0.id)
                }
              ) { p in
                Text(p.name).tag(Optional(p.id))
              }
            }
            if !s.selection.isEmpty { Toggle("Add selected papers", isOn: $addSelected) }
          }
        }
      }.formStyle(.grouped)
      Footer(valid: !f.name.clean.isEmpty) {
        if f.rule != nil { f.rule = rule }
        s.configure { c in
          c.folders.removeAll { $0.id == f.id }
          c.folders.append(f)
        }
        if addSelected { s.update(s.selection) { $0.collections.insert(f.id) } }
        s.source = .folder(f.id)
      }
    }.frame(width: 440, height: f.rule == nil ? 270 : 399)
  }
}
struct TagEditor: View {
  @EnvironmentObject var s: Store
  @ViewState var entry = ""
  @ViewState var remove = Set<String>()
  @ViewState var color = 0
  var body: some View {
    let applied = s.selected.flatMap(\.tags).distinctTags.sorted()
    VStack(alignment: .leading, spacing: 14) {
      Text("Manage tags · \(s.selection.count) selected").font(.title3.bold())
      if !applied.isEmpty {
        Text("Click an existing tag to remove it from the selection.").foregroundStyle(.secondary)
        ScrollView {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 105))]) {
            ForEach(applied, id: \.self) { t in
              Button {
                if !remove.insert(t).inserted { remove.remove(t) }
              } label: {
                HStack {
                  TagPill(text: t)
                  Image(systemName: remove.contains(t) ? "arrow.uturn.backward" : "xmark").font(
                    .caption2)
                }
              }.buttonStyle(.plain).opacity(remove.contains(t) ? 0.4 : 1)
            }
          }
        }.frame(maxHeight: 106)
      }
      TextField("Add tags, separated by commas", text: $entry).textFieldStyle(.roundedBorder)
      let term = entry.tagFields.last?.canonical ?? ""
      let matches = s.tags.filter { term.isEmpty || $0.canonical.contains(term) }.prefix(9)
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 99))]) {
        ForEach(matches, id: \.self) { t in
          Button {
            let prefix = entry.tagFields.dropLast()
            entry = (Array(prefix) + [t]).distinctTags.tagInput + ", "
          } label: {
            TagPill(text: t)
          }.buttonStyle(.plain)
        }
      }
      HStack {
        Text("New tag color")
        ForEach(Color.swatches.indices, id: \.self) { i in
          Button {
            color = i
          } label: {
            Circle().fill(Color.swatches[i]).frame(width: 19, height: 19).overlay {
              if color == i {
                Image(systemName: "checkmark").foregroundStyle(.white).font(.caption.bold())
              }
            }
          }.buttonStyle(.plain)
        }
      }
      Footer {
        s.configure { c in
          for tag in entry.tagList where c.colors[tag.canonical] == nil {
            c.colors[tag.canonical] = color
          }
        }
        let removed = Set(remove.map(\.canonical))
        s.update(s.selection) { p in
          let remaining = p.tags.filter { !removed.contains($0.canonical) }
          p.tags = (remaining + entry.tagList).distinctTags
        }
      }
    }.padding(20).frame(width: 440)
  }
}
struct EditPaper: View {
  @EnvironmentObject var s: Store
  let original: Paper
  @ViewState var p: Paper
  @ViewState var busy = false
  @ViewState var warning = ""
  @ViewState var find = ""
  init(original: Paper) {
    self.original = original
    _p = State(initialValue: original)
  }
  var body: some View {
    let stale = s.papers[p.id] != original
    let conflicting = s.papers.values.contains {
      $0.id != p.id && ($0.key == p.key || p.duplicates($0))
    }
    VStack(spacing: 0) {
      Form {
        Section("Publication") {
          TextField("Title", text: $p.title, axis: .vertical)
          TextField(
            "Authors", text: $p.authors, prompt: Text("Separate authors with semicolons"),
            axis: .vertical)
          TextField("Year", text: $p.year)
          TextField("Conference or journal", text: $p.venue)
          Picker(
            "Publication type",
            selection: Binding(
              get: { p.publicationType ?? (p.venue.isEmpty ? "misc" : "inproceedings") },
              set: { p.publicationType = $0 })
          ) {
            Text("Conference").tag("inproceedings")
            Text("Journal").tag("article")
            Text("Preprint or other").tag("misc")
            if let type = p.publicationType, !["inproceedings", "article", "misc"].contains(type) {
              Text(type).tag(type)
            }
          }
          TextField("Citation key", text: $p.key)
          TextField("DOI", text: $p.doi)
          TextField("arXiv ID", text: $p.arxiv)
          HStack {
            Button("Look Up Metadata") {
              busy = true
              warning = ""
              Task {
                do {
                  let result = try await Metadata.fetch(p)
                  p.apply(result)
                } catch { warning = error.localizedDescription }
                busy = false
              }
            }.disabled(busy || (p.doi.isEmpty && p.arxiv.isEmpty))
            if busy { ProgressView().controlSize(.small) }
            Text(warning).foregroundStyle(.secondary).font(.caption)
          }
        }
        Section("Abstract") { TextEditor(text: $p.abstract).frame(minHeight: 100) }
        Section("Related papers") {
          TextField("Find", text: $find)
          ForEach(
            s.papers.values.filter {
              $0.id != p.id && !$0.trashed
                && (find.isEmpty || $0.title.localizedCaseInsensitiveContains(find))
            }.sorted { $0.title < $1.title }
          ) { other in
            Toggle(
              other.title,
              isOn: Binding(
                get: { p.related.contains(other.id) },
                set: { on in
                  if on { p.related.insert(other.id) } else { p.related.remove(other.id) }
                }))
          }
        }
      }.formStyle(.grouped)
      if stale || conflicting {
        Text(
          stale
            ? "The paper changed. Reopen the editor to review the latest version."
            : "Another paper has the same identifier or citation key."
        ).foregroundStyle(.orange)
      }
      Footer(
        valid: !p.title.clean.isEmpty && !p.key.clean.isEmpty && !busy && !stale && !conflicting
      ) {
        if s.save(p) {
          s.update(p.related.subtracting(original.related)) { $0.related.insert(p.id) }
          s.update(original.related.subtracting(p.related)) { $0.related.remove(p.id) }
        }
      }
    }.frame(width: 565, height: 640)
  }
}
struct Preferences: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  @ViewState var naming = ""
  @ViewState var template = ""
  @ViewState var lookup = true
  var body: some View {
    VStack(spacing: 0) {
      Form {
        Section("Library location") {
          Text(s.library?.root.path ?? "No library open").textSelection(.enabled)
          HStack {
            Button("Choose Library…") {
              dismiss()
              s.chooseLibrary()
            }.disabled(!s.progress.isEmpty)
            Button("Show in Finder") {
              if let lib = s.library { NSWorkspace.shared.open(lib.root) }
            }
          }
          Text(
            "For sync, choose the same mirrored Google Drive folder on each Mac. Switching libraries leaves the previous folder in place."
          ).font(.caption).foregroundStyle(.secondary)
        }
        Section("Import") {
          Toggle("Look up DOI and arXiv identifiers online", isOn: $lookup)
          TextField("PDF filename", text: $naming)
          Text(
            "Use {author}, {year}, {title}, {venue} or {key}. Apply to existing files with Rename PDFs Using Pattern."
          ).font(.caption).foregroundStyle(.secondary)
        }
        Section("Markdown note template") {
          TextEditor(text: $template).font(.body.monospaced()).frame(height: 160)
        }
      }.formStyle(.grouped)
      Footer(valid: !naming.clean.isEmpty) {
        s.configure {
          $0.naming = naming
          $0.template = template
          $0.lookup = lookup
        }
      }
    }.frame(width: 550, height: 590).onAppear {
      naming = s.catalog.naming
      template = s.catalog.template
      lookup = s.catalog.lookup
    }
  }
}

struct LibraryTagEditor: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  let tag: String
  let deleting: Bool
  @ViewState private var name: String
  @ViewState private var errorText = ""
  @FocusState private var editing: Bool

  init(tag: String, deleting: Bool) {
    self.tag = tag
    self.deleting = deleting
    _name = State(initialValue: tag)
  }

  var body: some View {
    let change = try? TagChange(
      tag: tag, renameTo: deleting ? nil : name, papers: s.papers, catalog: s.catalog)
    let merging = change?.merging == true
    VStack(alignment: .leading, spacing: 15) {
      HStack(spacing: 10) {
        Image(systemName: deleting ? "trash" : "tag.fill")
          .foregroundStyle(deleting ? Color.red : s.color(tag))
        Text(deleting ? "Delete “\(tag)”?" : "Rename “\(tag)”").textSelection(.enabled)
      }.font(.title3.bold())
      if !deleting {
        TextField("New tag name", text: $name)
          .textFieldStyle(.roundedBorder).controlSize(.large).focused($editing)
          .onAppear { editing = true }
          .onChange(of: name) { _, _ in errorText = "" }
      }
      if let change {
        let count = change.papers.count
        let trashed = change.papers.values.filter(\.trashed).count
        VStack(alignment: .leading, spacing: 7) {
          Text("Applies to \(count) \(count == 1 ? "paper" : "papers") across your library.")
          if trashed > 0 { Text("Includes \(trashed) in Trash.") }
          if deleting {
            Text("Only the tag will be removed. All papers and notes will stay in place.")
          } else if merging, let target = change.destination {
            Text("“\(target)” already exists. Merging keeps its color and removes duplicate tags.")
          }
          if change.smartCount > 0 {
            Text(
              "Smart Collections affected: \(change.smartCount). \(deleting ? "The tag condition will be removed." : "Tag filters will follow the rename.")"
            )
            if change.unfilteredCount > 0 {
              Text(
                "This will leave \(change.unfilteredCount) with no filters, showing all active papers."
              )
              .foregroundStyle(.orange)
            }
          }
        }.fixedSize(horizontal: false, vertical: true)
      } else {
        Text(name.clean.isEmpty ? "Enter a tag name." : "This tag is no longer in the library.")
          .foregroundStyle(.secondary)
      }
      if !errorText.isEmpty {
        Text(errorText).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
      }
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button(
          deleting ? "Delete Tag" : merging ? "Merge Tags" : "Rename Tag",
          role: deleting ? .destructive : nil
        ) {
          guard let change else { return }
          do {
            try s.applyTagChange(change)
            dismiss()
          } catch { errorText = error.localizedDescription }
        }
        .buttonStyle(.borderedProminent)
        .tint(deleting ? Color.red : Color.pine)
        .disabled(change == nil || (!deleting && name.clean == tag) || !s.progress.isEmpty)
      }
    }
    .padding(22).frame(width: 420)
  }
}
