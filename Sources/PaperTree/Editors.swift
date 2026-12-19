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
    Picker("Search in", selection: $f.scope) {
      ForEach(SearchScope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
    }
    TextField("Keywords", text: $f.query, prompt: Text("Words or a quoted phrase"))
    TextField("All tags", text: $f.tags, prompt: Text("Separate with commas"))
      .help("Use double quotes around a tag containing commas.")
    TextField("Any venue", text: $f.venue, prompt: Text("ICML, NeurIPS"))
    LabeledContent("Year") {
      TextField("From", text: $f.from).labelsHidden().frame(width: 74)
      Text("–")
      TextField("To", text: $f.to).labelsHidden().frame(width: 74)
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
    }.frame(width: 440, height: f.rule == nil ? 270 : 405)
  }
}
private struct VenueField: View {
  @EnvironmentObject private var store: Store
  @Binding var venue: String
  let paperID: UUID
  @FocusState private var focused: Bool

  var body: some View {
    let field = TextField("Conference or journal", text: $venue).focused($focused)
    let suggestions =
      focused ? venueSuggestions(for: venue, in: store.papers, excluding: paperID) : []
    if #available(macOS 15, *) {
      field.textInputSuggestions(suggestions, id: \.self) { name in
        Text(verbatim: name).textInputCompletion(name)
      }
    } else {
      field
      if !suggestions.isEmpty {
        VStack(alignment: .leading, spacing: 6) {
          ForEach(suggestions, id: \.self) { name in
            Button {
              venue = name
              focused = false
            } label: {
              Text(verbatim: name).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(Color.pine)
          }
        }
      }
    }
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
          VenueField(venue: $p.venue, paperID: p.id)
          if s.catalog.venueName(p.venue) != p.venue.clean {
            LabeledContent("Grouped under", value: s.catalog.venueName(p.venue)).font(.caption)
              .foregroundStyle(Color.mutedInk)
          }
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
  @ViewState private var tab = 0
  private var changed: Bool {
    naming != s.catalog.naming || template != s.catalog.template || lookup != s.catalog.lookup
  }

  var body: some View {
    VStack(spacing: 0) {
      Picker("Library Settings", selection: $tab) {
        Text("Library").tag(0)
        Text("Import & Notes").tag(1)
      }.labelsHidden().pickerStyle(.segmented).frame(width: 288).padding(.top, 20)
        .disabled(s.transferring)
      if tab == 0 {
        LibrarySettings(hasEdits: changed)
      } else {
        Form {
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
        }.formStyle(.grouped).scrollContentBackground(.hidden)
      }
      Divider()
      if changed {
        Footer(valid: !naming.clean.isEmpty && s.library != nil) {
          s.configure {
            $0.naming = naming
            $0.template = template
            $0.lookup = lookup
          }
        }.disabled(s.transferring)
      } else {
        HStack {
          Spacer()
          Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent).disabled(s.transferring)
        }.padding()
      }
    }.frame(width: 570, height: 545).background(Color.paperPanel)
      .interactiveDismissDisabled(s.transferring)
      .onAppear {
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
            if s.catalog.tagBranch(tag).count > 1 {
              Text("Its subtags will move up one level.")
            }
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
