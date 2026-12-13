import PaperTreeCore
import SwiftUI
import WebKit

struct NoteView: View {
  let key: NoteKey
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  @Environment(\.openWindow) var openWindow
  @ViewState private var lib: Library?
  @ViewState private var text = ""
  @ViewState private var baseline: Data?
  @ViewState private var mode = 0
  @ViewState private var conflict = ""
  @ViewState private var pending: Task<Void, Never>?
  @ViewState private var dirty = false
  @ViewState private var versions = [URL]()
  @ViewState private var history = false
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 12) {
        Picker("View", selection: $mode) {
          Text("Write").tag(0)
          Text("Split").tag(1)
          Text("Preview").tag(2)
        }
        .labelsHidden().pickerStyle(.segmented).frame(width: 212)
        Spacer()
        Menu {
          Button("Insert Template") { insert(s.catalog.template) }
          Button("Insert Image…") {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.image]
            if panel.runModal() == .OK, let url = panel.url, let image = NSImage(contentsOf: url),
              let markdown = addImage(image)
            {
              insert(markdown)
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
                insert(
                  "[\(p.title.replacingOccurrences(of:"]",with:"\\]"))](papertree://paper/\(p.id.uuidString))"
                )
              }
            }
          }
        } label: {
          Label("Insert", systemImage: "plus")
        }.fixedSize()
        Button {
          if let lib {
            versions = lib.versions(lib.notes(key.id))
            history = true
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
      HSplitView {
        if mode != 2 {
          MarkdownEditor(text: Binding(get: { text }, set: edit), addImage: addImage)
            .frame(minWidth: 220, maxWidth: .infinity, maxHeight: .infinity)
        }
        if mode != 0, let lib {
          Preview(text: text, folder: lib.directory(key.id)) { id in
            if s.papers[id] != nil { openWindow(value: NoteKey(id: id, root: key.root)) }
          }.frame(minWidth: 220, maxWidth: .infinity, maxHeight: .infinity)
        }
      }
      Divider()
      HStack {
        Text("\(text.split(whereSeparator:\.isWhitespace).count) words")
        Spacer()
        Label(
          conflict.isEmpty ? (dirty ? "Saving…" : "Saved") : "Check changes",
          systemImage: conflict.isEmpty ? "checkmark.circle" : "exclamationmark.triangle")
      }.font(.caption).foregroundStyle(.secondary).padding(10)
    }
    .frame(minWidth: 530, minHeight: 360)
    .background(Color.paperPanel)
    .navigationTitle(s.papers[key.id]?.title ?? "PaperTree Notes")
    .onAppear {
      guard s.library?.root == key.root, s.papers[key.id] != nil else {
        dismiss()
        return
      }
      lib = s.library
      load(force: true)
    }
    .onChange(of: s.library?.root) { _, root in
      if root != key.root {
        flush()
        dismiss()
      }
    }
    .onChange(of: s.refreshID) { _, _ in load() }
    .onDisappear { flush() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) {
      _ in flush()
    }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
      flush()
    }
    .sheet(isPresented: $history) {
      VStack(alignment: .leading) {
        Text("Note history").font(.title2.bold())
        Text("Restoring a version keeps the current text in history.").foregroundStyle(.secondary)
        List(versions, id: \.self) { url in
          let value = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
          HStack {
            VStack(alignment: .leading) {
              Text(Date(timeIntervalSince1970: lib?.stamp(url) ?? 0).formatted()).font(.headline)
              Text(value.isEmpty ? "Empty note" : value).lineLimit(3)
            }
            Spacer()
            Button("Restore") {
              load(force: true)
              edit(value)
              flush()
              history = false
            }
          }.padding(.vertical, 4)
        }.overlay {
          if versions.isEmpty { Text("No earlier versions").foregroundStyle(.secondary) }
        }
        Button("Close") { history = false }.keyboardShortcut(.cancelAction)
      }.frame(width: 480, height: 400).padding(20)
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
        dirty = false
        conflict = ""
      }
    } catch { conflict = error.localizedDescription }
  }
  func edit(_ value: String) {
    text = value
    dirty = true
    pending?.cancel()
    pending = Task {
      try? await Task.sleep(for: .milliseconds(650))
      if !Task.isCancelled { flush() }
    }
  }
  func insert(_ value: String) { edit(text + (text.isEmpty ? "" : "\n\n") + value + "\n") }
  func flush() {
    guard let lib, dirty else { return }
    pending?.cancel()
    do {
      let data = Data(text.utf8)
      try lib.save(data, to: lib.notes(key.id), expected: baseline)
      baseline = data
      dirty = false
      conflict = ""
      if s.library === lib { s.refresh() }
    } catch { conflict = error.localizedDescription }
  }
  func addImage(_ image: NSImage) -> String? {
    guard let lib, let tiff = image.tiffRepresentation,
      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    else { return nil }
    let relative = "Images/" + UUID().uuidString + ".png"
    let path = lib.directory(key.id).appendingPathComponent(relative)
    do {
      try FileManager.default.createDirectory(
        at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
      try png.write(to: path, options: .atomic)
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
    v.isAutomaticQuoteSubstitutionEnabled = false
    v.isAutomaticDashSubstitutionEnabled = false
    v.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
    v.delegate = context.coordinator
    scroll.documentView = v
    return scroll
  }
  func updateNSView(_ scroll: NSScrollView, context: Context) {
    guard let view = scroll.documentView as? PasteView else { return }
    context.coordinator.parent = self
    view.addImage = addImage
    if view.string != text { view.string = text }
  }
}
struct Preview: NSViewRepresentable {
  let text: String
  let folder: URL
  let follow: (UUID) -> Void
  final class Delegate: NSObject, WKNavigationDelegate {
    var parent: Preview
    var ready = false
    var last: String?
    init(_ parent: Preview) { self.parent = parent }
    @MainActor func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
      ready = true
      render(webView)
    }
    @MainActor func webView(
      _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
      decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
      if action.navigationType == .linkActivated, let url = action.request.url {
        if url.scheme == "papertree", let id = UUID(uuidString: url.lastPathComponent) {
          parent.follow(id)
        } else if ["https", "http"].contains(url.scheme ?? "") {
          NSWorkspace.shared.open(url)
        }
        decisionHandler(.cancel)
      } else {
        decisionHandler(action.request.url?.isFileURL == true ? .allow : .cancel)
      }
    }
    @MainActor func render(_ web: WKWebView) {
      guard ready, last != parent.text else { return }
      last = parent.text
      var images = [String: String]()
      let dir = parent.folder.appendingPathComponent("Images")
      for file
        in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))
        ?? [] where file.pathExtension == "png" && parent.text.contains(file.lastPathComponent)
      {
        if let data = try? Data(contentsOf: file) {
          images["Images/" + file.lastPathComponent] =
            "data:image/png;base64," + data.base64EncodedString()
        }
      }
      web.callAsyncJavaScript(
        "window.renderNote(text,images)", arguments: ["text": parent.text, "images": images],
        in: nil, in: .page, completionHandler: nil)
    }
  }
  func makeCoordinator() -> Delegate { Delegate(self) }
  func makeNSView(context: Context) -> WKWebView {
    let web = WKWebView()
    web.navigationDelegate = context.coordinator
    let dir = Bundle.main.resourceURL!.appendingPathComponent("Web")
    web.loadFileURL(dir.appendingPathComponent("preview.html"), allowingReadAccessTo: dir)
    return web
  }
  func updateNSView(_ web: WKWebView, context: Context) {
    context.coordinator.parent = self
    context.coordinator.render(web)
  }
}
