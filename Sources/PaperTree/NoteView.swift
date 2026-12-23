import PaperTreeCore
import SwiftUI

/// Keep each SwiftUI note scene (and its editor, undo stack and draft) alive
/// while AppKit handles tab selection, movement and closing.
private struct NoteTab: NSViewRepresentable {
  let root: URL

  final class Anchor: NSView {
    let group: String
    weak var attached: NSWindow?

    init(root: URL) {
      group = "PaperTree.Notes." + digest(Data(root.path.utf8))
      super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      guard let window, window !== attached else { return }
      attached = window
      window.tabbingIdentifier = group
      window.tabbingMode = .preferred
      // Wait for SwiftUI to finish ordering the new window before joining it.
      DispatchQueue.main.async { [weak window, weak self] in
        // AppKit can give a lone window a tab group before it has any peers.
        guard let self, let window, self.window === window,
          (window.tabbedWindows?.count ?? 0) < 2,
          let host = NSApp.orderedWindows.first(where: {
            $0 !== window && $0.tabbingIdentifier == self.group && $0.isVisible
              && !$0.isMiniaturized
          })
        else { return }
        host.addTabbedWindow(window, ordered: .above)
        window.makeKeyAndOrderFront(nil)
      }
    }
  }

  func makeNSView(context: Context) -> Anchor { Anchor(root: root) }
  func updateNSView(_ view: Anchor, context: Context) {}
}

struct NoteView: View {
  let key: NoteKey
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  @Environment(\.openWindow) var openWindow
  @ViewState private var lib: Library?
  @ViewState private var text = ""
  @ViewState private var baseline: Data?
  @StateObject private var editor = NoteEditorSession()
  @AppStorage(NoteFontSize.key) private var fontSize = NoteFontSize.standard
  @AppStorage("checkNoteSpelling") private var checkSpelling = true
  @ViewState private var source = false
  @ViewState private var version = 0
  @ViewState private var conflict = ""
  @ViewState private var pending: Task<Void, Never>?
  @ViewState private var dirty = false
  private struct History: Identifiable {
    let id = UUID()
    let versions: [URL]
  }
  @ViewState private var history: History?
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 12) {
        if editor.failed {
          Text("Source").font(.headline)
        } else {
          Picker("View", selection: $source) {
            Text("Live Editor").tag(false)
            Text("Source").tag(true)
          }.labelsHidden().pickerStyle(.segmented).frame(width: 164)
          HStack(spacing: 4) {
            formatButton("bold", icon: "bold", help: "Bold (⌘B)")
            formatButton("italic", icon: "italic", help: "Italic (⌘I)")
            formatButton("link", icon: "link", help: "Link (⌘K)")
          }.disabled(!editor.ready)
        }
        Spacer()
        Menu {
          Button("Insert Template") { insert(s.catalog.template) }
          Button("Insert Image…") {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.image]
            if panel.runModal() == .OK, let url = panel.url, let image = NSImage(contentsOf: url),
              let markdown = addImage(image)
            {
              insert(markdown, inline: true)
            }
          }
          let annotations = (s.marks[key.id] ?? []).filter { !$0.text.isEmpty }
          Button("Insert PDF Annotations") {
            insert(
              annotations.map {
                "> " + $0.text.replacingOccurrences(of: "\n", with: "\n> ")
                  + "\n\n*Page \($0.page)*"
              }.joined(separator: "\n\n"))
          }.disabled(annotations.isEmpty)
          Menu("Link Paper") {
            ForEach(
              s.papers.values.filter { !$0.trashed && $0.id != key.id }.sorted {
                $0.title < $1.title
              }
            ) { p in
              Button(p.title) {
                insert(p.noteCitation, inline: true)
              }
            }
          }
        } label: {
          Label("Insert", systemImage: "plus")
        }.fixedSize().disabled(!editor.ready && !editor.failed)
        Button {
          flush()
          if let lib {
            history = History(versions: lib.versions(lib.notes(key.id)))
          }
        } label: {
          Label("History", systemImage: "clock.arrow.circlepath")
        }
      }.padding(12)
      if !conflict.isEmpty {
        HStack {
          Text(conflict).foregroundStyle(.orange).font(.callout)
          Spacer()
          Button("Reload") { load(force: true) }
        }.padding()
      }
      Divider()
      if editor.failed {
        Text("The live editor couldn’t load. You can still edit the Markdown source.")
          .font(.callout).foregroundStyle(Color.amber).padding(8)
        MarkdownEditor(
          text: Binding(get: { text }, set: edit), fontSize: fontSize, checkSpelling: checkSpelling,
          addImage: addImage)
      } else if let lib {
        NoteEditor(
          session: editor, store: s, key: key, text: text, version: version, source: source,
          fontSize: $fontSize,
          checkSpelling: checkSpelling,
          folder: lib.directory(key.id), edit: edit, flush: flush, addImage: addImage
        ) { id in
          if s.library?.root == key.root, s.papers[id]?.trashed == false {
            openWindow(value: NoteKey(id: id, root: key.root))
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        Spacer()
      }
      Divider()
      HStack {
        Text("\(text.split(whereSeparator:\.isWhitespace).count) words")
        if !editor.failed {
          Text("Type @ to cite a paper").foregroundStyle(Color.mutedInk)
        }
        Spacer()
        if !conflict.isEmpty {
          Label("Check changes", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
        } else if dirty {
          Label("Saving…", systemImage: "clock")
        } else {
          Label("Saved", systemImage: "checkmark.circle")
        }
        Button("Save", action: flush)
          .keyboardShortcut("s").controlSize(.small).disabled(!dirty)
          .help("Save now (⌘S). Notes also save automatically after you pause typing.")
      }.font(.caption).foregroundStyle(.secondary).padding(10)
    }
    .disabled(s.transferring)
    .frame(minWidth: 550, minHeight: 360)
    .background(Color.paperPanel)
    .background(NoteTab(root: key.root).frame(width: 0, height: 0))
    .navigationTitle(s.papers[key.id]?.title ?? "PaperTree Notes")
    .onAppear {
      guard s.library?.root == key.root, s.papers[key.id] != nil else {
        dismiss()
        return
      }
      if lib == nil {
        lib = s.library
        load(force: true)
      }
    }
    .onChange(of: s.library?.root) { _, root in
      if root != key.root {
        flush()
        dismiss()
      }
    }
    .onChange(of: s.noteJump?.id, initial: true) { _, _ in revealBacklink() }
    .onChange(of: editor.ready) { _, _ in revealBacklink() }
    .onChange(of: s.refreshID) { _, _ in load() }
    .onDisappear {
      flush()
      s.pendingNotes.remove(key)
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) {
      _ in flush()
    }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
      flush()
    }
    .sheet(item: $history) { snapshot in
      VStack(alignment: .leading) {
        Text("Note history").font(.title2.bold())
        Text("Restoring a version keeps the current text in history.").foregroundStyle(.secondary)
        List(snapshot.versions, id: \.self) { url in
          let value = try? String(contentsOf: url, encoding: .utf8)
          HStack {
            VStack(alignment: .leading) {
              Text(Date(timeIntervalSince1970: lib?.stamp(url) ?? 0).formatted()).font(.headline)
              Text(value.map { $0.isEmpty ? "Empty note" : $0 } ?? "Unavailable").lineLimit(3)
            }
            Spacer()
            Button("Restore") {
              guard let value else { return }
              version += 1
              edit(value)
              flush()
              history = nil
            }.disabled(value == nil)
          }.padding(.vertical, 4)
        }.overlay {
          if snapshot.versions.isEmpty { Text("No earlier versions").foregroundStyle(.secondary) }
        }
        Button("Close") { history = nil }.keyboardShortcut(.cancelAction)
      }.frame(width: 480, height: 400).padding(20)
    }
  }
  private func revealBacklink() {
    guard editor.ready, let jump = s.noteJump, jump.key == key else { return }
    s.noteJump = nil
    if let link = jump.link.resolved(in: text) {
      editor.reveal(link)
    } else {
      s.message = "This reference is no longer in the note."
    }
  }

  func load(force: Bool = false) {
    guard let lib, force || (!dirty && conflict.isEmpty) else { return }
    do {
      let data = try lib.read(lib.notes(key.id))
      if force || data != baseline {
        pending?.cancel()
        baseline = data
        text = String(decoding: data ?? Data(), as: UTF8.self)
        version += 1
        dirty = false
        s.pendingNotes.remove(key)
        conflict = ""
      }
    } catch { conflict = error.localizedDescription }
  }
  func edit(_ value: String) {
    text = value
    dirty = true
    s.pendingNotes.insert(key)
    pending?.cancel()
    pending = Task {
      try? await Task.sleep(for: .milliseconds(650))
      if !Task.isCancelled { flush() }
    }
  }
  func formatButton(_ command: String, icon: String, help: String) -> some View {
    Button {
      editor.command(command)
    } label: {
      Image(systemName: icon).frame(width: 21, height: 23).contentShape(Rectangle())
    }.buttonStyle(.plain).foregroundStyle(Color.pine).help(help).accessibilityLabel(help)
  }
  func insert(_ value: String, inline: Bool = false) {
    if editor.failed {
      edit(text + (text.isEmpty ? "" : "\n\n") + value + "\n")
    } else {
      editor.command(inline ? "insert" : "block", text: value)
    }
  }
  func flush() {
    guard let lib, dirty else { return }
    pending?.cancel()
    do {
      let data = Data(text.utf8)
      try lib.save(data, to: lib.notes(key.id), expected: baseline)
      baseline = data
      dirty = false
      s.pendingNotes.remove(key)
      conflict = ""
      if s.library === lib { s.refresh() }
    } catch { conflict = error.localizedDescription }
  }
  func addImage(_ image: NSImage) -> String? {
    guard let lib, let tiff = image.tiffRepresentation,
      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    else { return nil }
    do {
      let relative = try NoteImage.save(png, in: lib.directory(key.id))
      return "![Image](\(relative))"
    } catch {
      conflict = error.localizedDescription
      return nil
    }
  }
}

final class PasteView: NSTextView {
  var addImage: ((NSImage) -> String?)?
  override func paste(_ sender: Any?) {
    if NSPasteboard.general.string(forType: .string) == nil,
      let image = NSImage(pasteboard: .general), let markdown = addImage?(image)
    {
      insertText(markdown, replacementRange: selectedRange())
    } else {
      pasteAsPlainText(sender)
    }
  }
}
struct MarkdownEditor: NSViewRepresentable {
  @Binding var text: String
  let fontSize: Int
  let checkSpelling: Bool
  let addImage: (NSImage) -> String?
  final class Delegate: NSObject, NSTextViewDelegate {
    var parent: MarkdownEditor
    init(_ parent: MarkdownEditor) { self.parent = parent }
    func textDidChange(_ notification: Notification) {
      if let view = notification.object as? NSTextView { parent.text = view.string }
    }
  }
  func makeCoordinator() -> Delegate { Delegate(self) }
  func makeNSView(context: Context) -> NSScrollView {
    let scroll = NSScrollView()
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    let v = PasteView(frame: .zero)
    v.autoresizingMask = [.width]
    v.isVerticallyResizable = true
    v.isHorizontallyResizable = false
    v.maxSize = NSSize(
      width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    v.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
    v.textContainer?.widthTracksTextView = true
    v.textContainerInset = NSSize(width: 18, height: 20)
    v.backgroundColor = NSColor(Color.parchment)
    scroll.backgroundColor = NSColor(Color.parchment)
    v.isRichText = false
    v.allowsUndo = true
    v.isAutomaticSpellingCorrectionEnabled = false
    v.isAutomaticQuoteSubstitutionEnabled = false
    v.isAutomaticDashSubstitutionEnabled = false
    v.delegate = context.coordinator
    scroll.documentView = v
    return scroll
  }
  func updateNSView(_ scroll: NSScrollView, context: Context) {
    guard let view = scroll.documentView as? PasteView else { return }
    context.coordinator.parent = self
    if view.font?.pointSize != CGFloat(fontSize) {
      view.font = .monospacedSystemFont(ofSize: CGFloat(fontSize), weight: .regular)
    }
    view.isEditable = context.environment.isEnabled
    view.isContinuousSpellCheckingEnabled = checkSpelling
    view.addImage = addImage
    if view.string != text { view.string = text }
  }
}
