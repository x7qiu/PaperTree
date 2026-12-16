import PaperTreeCore
import SwiftUI
import WebKit

/// One session per note window. The document stays in CodeMirror when the
/// presentation changes. Only explicit loads and restores reset its history.
@MainActor final class NoteEditorSession: ObservableObject {
  @Published var ready = false
  @Published var failed = false
  weak var web: NoteWebView?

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
  var enabled = true
  var pasteImage: ((NSImage) -> String?)?

  // Resolve shortcuts before the app menu (where ⌘I normally means Import).
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    let flags = event.modifierFlags.intersection([.command, .shift, .control, .option])
    if enabled, session?.ready == true, let key = event.charactersIgnoringModifiers?.lowercased(),
      let responder = window?.firstResponder as? NSView,
      responder === self || responder.isDescendant(of: self)
    {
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
  let text: String
  let version: Int
  let source: Bool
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
    var enabled: Bool?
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
      let reload = sentVersion != parent.version
      guard reload || source != parent.source || enabled != web.enabled else { return }
      source = parent.source
      enabled = web.enabled
      sentVersion = parent.version
      var options: [String: Any] = [
        "source": parent.source, "enabled": web.enabled, "version": parent.version,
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
      var response: String?
      defer { replyHandler(response, nil) }
      switch action {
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
    web.enabled = context.environment.isEnabled
    web.pasteImage = addImage
    context.coordinator.update(web)
  }

  static func dismantleNSView(_ web: NoteWebView, coordinator: Coordinator) {
    web.configuration.userContentController.removeScriptMessageHandler(
      forName: "notes", contentWorld: .page)
    web.navigationDelegate = nil
    web.pasteImage = nil
  }
}
