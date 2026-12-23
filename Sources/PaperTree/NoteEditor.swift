import PaperTreeCore
import SwiftUI
import WebKit

/// One session per note window. The document stays in CodeMirror when the
/// presentation changes. Only explicit loads and restores reset its history.
@MainActor final class NoteEditorSession: ObservableObject {
  @Published var ready = false
  @Published var failed = false
  weak var web: NoteWebView?

  func reveal(_ link: NoteBacklink) {
    guard ready, let web else { return }
    web.window?.makeFirstResponder(web)
    web.callAsyncJavaScript(
      "window.paperTree.reveal(first, last)",
      arguments: ["first": link.firstLine, "last": link.lastLine], in: nil, in: .page,
      completionHandler: nil)
  }

  func command(_ name: String, text: String = "") {
    guard ready, let web, web.enabled else { return }
    web.window?.makeFirstResponder(web)
    web.callAsyncJavaScript(
      "return window.paperTree.command(name, text)",
      arguments: ["name": name, "text": text], in: nil, in: .page
    ) { [weak self] result in
      if case .failure = result { self?.failed = true }
    }
  }
}

final class NoteWebView: WKWebView {
  weak var session: NoteEditorSession?
  let spelling = NoteSpelling()
  var enabled = true
  var fontSize: Binding<Int>?

  // A click coming from a PDF viewer should place the caret immediately.
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
    enabled && event?.type == .leftMouseDown || super.acceptsFirstMouse(for: event)
  }

  override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
    super.willOpenMenu(menu, with: event)
    spelling.addSuggestions(to: menu, in: self)
  }
  var pasteImage: ((NSImage) -> String?)?

  // Resolve shortcuts before the app menu (where ⌘I normally means Import).
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    let flags = event.modifierFlags.intersection([.command, .shift, .control, .option])
    if enabled, session?.ready == true, let key = event.charactersIgnoringModifiers?.lowercased(),
      let responder = window?.firstResponder as? NSView,
      responder === self || responder.isDescendant(of: self)
    {
      if let fontSize, flags == .command || flags == [.command, .shift] {
        switch key {
        case "+", "=":
          fontSize.wrappedValue = min(fontSize.wrappedValue + 1, NoteFontSize.range.upperBound)
          return true
        case "-":
          fontSize.wrappedValue = max(fontSize.wrappedValue - 1, NoteFontSize.range.lowerBound)
          return true
        case "0":
          fontSize.wrappedValue = NoteFontSize.standard
          return true
        default: break
        }
      }
      if flags == .command {
        if let command = ["b": "bold", "i": "italic", "k": "link", "z": "undo"][key] {
          session?.command(command)
          return true
        }
        if key == "v", NSPasteboard.general.string(forType: .string) == nil,
          let image = NSImage(pasteboard: .general)
        {
          if let markdown = pasteImage?(image) { session?.command("insert", text: markdown) }
          return true
        }
      }
      if flags == [.command, .shift], key == "z" {
        session?.command("redo")
        return true
      }
    }
    return super.performKeyEquivalent(with: event)
  }
}

struct NoteEditor: NSViewRepresentable {
  let session: NoteEditorSession
  let store: Store
  let key: NoteKey
  let text: String
  let version: Int
  let source: Bool
  @Binding var fontSize: Int
  let checkSpelling: Bool
  let folder: URL
  let edit: (String) -> Void
  let flush: () -> Void
  let addImage: (NSImage) -> String?
  let follow: (UUID) -> Void

  @MainActor
  final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandlerWithReply {
    var parent: NoteEditor
    var loaded = false
    var sentVersion: Int?
    var source: Bool?
    var fontSize: Int?
    var enabled: Bool?
    var checkSpelling: Bool?
    var suggestionTask: Task<Void, Never>?
    init(_ parent: NoteEditor) { self.parent = parent }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
      loaded = true
      if let web = webView as? NoteWebView { update(web) }
    }

    func webView(
      _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
      withError error: Error
    ) {
      parent.session.failed = true
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
      parent.session.failed = true
    }

    func update(_ web: NoteWebView) {
      guard loaded else { return }
      // Resizing text must leave the document, selection and undo stack intact.
      if fontSize != parent.fontSize {
        fontSize = parent.fontSize
        web.callAsyncJavaScript(
          "window.paperTree.setFontSize(size)",
          arguments: ["size": parent.fontSize], in: nil, in: .page, completionHandler: nil)
      }
      let reload = sentVersion != parent.version
      guard
        reload || source != parent.source || enabled != web.enabled
          || checkSpelling != parent.checkSpelling
      else { return }
      checkSpelling = parent.checkSpelling
      source = parent.source
      enabled = web.enabled
      sentVersion = parent.version
      var options: [String: Any] = [
        "source": parent.source, "enabled": web.enabled, "version": parent.version,
        "checkSpelling": parent.checkSpelling,
      ]
      if reload { options["text"] = parent.text }
      let script = reload ? "window.paperTree.load(options)" : "window.paperTree.configure(options)"
      web.callAsyncJavaScript(script, arguments: ["options": options], in: nil, in: .page) {
        [weak self] result in
        guard let self else { return }
        switch result {
        case .success: self.parent.session.ready = true
        case .failure: self.parent.session.failed = true
        }
      }
    }

    func webView(
      _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
      decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
      if let url = action.request.url {
        if action.navigationType == .linkActivated {
          open(url)
        } else if !loaded, url.isFileURL && url.lastPathComponent == "editor.html" {
          decisionHandler(.allow)
          return
        }
      }
      decisionHandler(.cancel)
    }

    private func open(_ url: URL) {
      if url.scheme == "papertree", url.host == "paper",
        let id = UUID(uuidString: url.lastPathComponent)
      {
        parent.follow(id)
      } else if ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
        NSWorkspace.shared.open(url)
      }
    }

    func userContentController(
      _ userContentController: WKUserContentController,
      didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void
    ) {
      guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any],
        let action = body["action"] as? String
      else {
        replyHandler(nil, "Invalid message")
        return
      }
      if action == "spell" {
        if checkSpelling == true, let text = body["text"] as? String,
          let web = message.webView as? NoteWebView
        {
          web.spelling.check(text, reply: replyHandler)
        } else {
          replyHandler([], nil)
        }
        return
      }
      if action == "papers", let query = body["query"] as? String, query.count <= 160 {
        suggestionTask?.cancel()
        let store = parent.store, key = parent.key
        suggestionTask = Task {
          let results = try? await store.citationSuggestions(query, excluding: key.id)
          guard !Task.isCancelled, store.library?.root == key.root, let results else {
            replyHandler([], nil)
            return
          }
          replyHandler(results.map { paper in
            ["title": paper.title, "markdown": paper.noteCitation,
             "detail": [paper.first, paper.year, store.overview.venue(for: paper)]
               .filter { !$0.isEmpty }.joined(separator: " · ")]
          }, nil)
        }
        return
      }
      var response: Any?
      defer { replyHandler(response, nil) }
      switch action {
      case "paperPreview", "paperPDF":
        let store = parent.store
        guard store.library?.root == parent.key.root, let raw = body["id"] as? String,
          let id = UUID(uuidString: raw), let paper = store.papers[id], !paper.trashed
        else { return }
        if action == "paperPDF" {
          if !paper.file.isEmpty { store.openPDF(paper) }
          return
        }
        let abstract = paper.abstract.clean.isEmpty
          ? PaperAbstract.extract(from: store.preview(id).body) ?? "" : paper.abstract.clean
        response = [
          "title": paper.title, "authors": paper.authors, "year": paper.year,
          "venue": store.overview.venue(for: paper), "tags": paper.displayTags,
          "abstract": String(abstract.prefix(500)), "pdf": !paper.file.isEmpty,
        ] as [String: Any]
      case "suggest":
        if checkSpelling == true, enabled == true, let word = body["word"] as? String {
          (message.webView as? NoteWebView)?.spelling.pending = word
        }
      case "edit":
        if body["generation"] as? Int == parent.version, let text = body["text"] as? String {
          parent.edit(text)
        }
      case "flush": parent.flush()
      case "image":
        guard let path = body["path"] as? String, let data = NoteImage.read(path, in: parent.folder)
        else {
          response = ""
          return
        }
        response = "data:image/png;base64," + data.base64EncodedString()
      case "paste":
        guard enabled == true, body["generation"] as? Int == parent.version,
          let encoded = body["data"] as? String, let data = Data(base64Encoded: encoded),
          let image = NSImage(data: data)
        else { return }
        response = parent.addImage(image)
      case "open":
        if let raw = body["url"] as? String, let url = URL(string: raw) { open(url) }
      default: break
      }
    }
  }

  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeNSView(context: Context) -> NoteWebView {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.userContentController.addScriptMessageHandler(
      context.coordinator, contentWorld: .page, name: "notes")
    let web = NoteWebView(frame: .zero, configuration: config)
    web.navigationDelegate = context.coordinator
    web.session = session
    session.web = web
    guard
      let url = Bundle.main.url(forResource: "editor", withExtension: "html", subdirectory: "Web")
    else {
      DispatchQueue.main.async { session.failed = true }
      return web
    }
    web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    return web
  }

  func updateNSView(_ web: NoteWebView, context: Context) {
    context.coordinator.parent = self
    web.fontSize = $fontSize
    web.enabled = context.environment.isEnabled
    web.pasteImage = addImage
    context.coordinator.update(web)
  }

  static func dismantleNSView(_ web: NoteWebView, coordinator: Coordinator) {
    coordinator.suggestionTask?.cancel()
    web.configuration.userContentController.removeScriptMessageHandler(
      forName: "notes", contentWorld: .page)
    web.spelling.close()
    web.navigationDelegate = nil
    web.pasteImage = nil
    web.fontSize = nil
  }
}
