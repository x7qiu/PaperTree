import AppKit

/// One document tag per editor keeps "Ignore Spelling" local to that note.
@MainActor final class NoteSpelling: NSObject {
  private let tag = NSSpellChecker.uniqueSpellDocumentTag()
  var pending: String?
  private weak var web: NoteWebView?

  func close() {
    NSSpellChecker.shared.closeSpellDocument(withTag: tag)
  }

  func check(_ text: String, reply: @escaping (Any?, String?) -> Void) {
    NSSpellChecker.shared.requestChecking(
      of: text, range: NSRange(location: 0, length: text.utf16.count),
      types: NSTextCheckingResult.CheckingType.spelling.rawValue, options: [:],
      inSpellDocumentWithTag: tag
    ) { _, results, _, _ in
      let ranges = results.compactMap { result -> [Int]? in
        guard result.resultType == .spelling, result.range.length > 0 else { return nil }
        return [result.range.location, NSMaxRange(result.range)]
      }
      DispatchQueue.main.async { reply(ranges, nil) }
    }
  }

  func addSuggestions(to menu: NSMenu, in web: NoteWebView) {
    guard let word = pending else { return }
    pending = nil
    self.web = web
    let guesses =
      NSSpellChecker.shared.guesses(
        forWordRange: NSRange(location: 0, length: word.utf16.count),
        in: word, language: nil, inSpellDocumentWithTag: tag) ?? []
    menu.insertItem(.separator(), at: 0)
    func add(_ title: String, _ action: Selector) {
      let item = menu.insertItem(withTitle: title, action: action, keyEquivalent: "", at: 0)
      item.target = self
      item.representedObject = word
    }
    add("Learn Spelling", #selector(learn))
    add("Ignore Spelling", #selector(ignore))
    for guess in guesses.prefix(8).reversed() { add(guess, #selector(replace)) }
    if guesses.isEmpty {
      menu.insertItem(withTitle: "No suggestions", action: nil, keyEquivalent: "", at: 0)
    }
  }

  @objc private func learn(_ item: NSMenuItem) {
    guard let word = item.representedObject as? String else { return }
    NSSpellChecker.shared.learnWord(word)
    correct(word)
  }
  @objc private func ignore(_ item: NSMenuItem) {
    guard let word = item.representedObject as? String else { return }
    NSSpellChecker.shared.ignoreWord(word, inSpellDocumentWithTag: tag)
    correct(word)
  }
  @objc private func replace(_ item: NSMenuItem) {
    guard let word = item.representedObject as? String else { return }
    correct(word, replacement: item.title)
  }
  private func correct(_ word: String, replacement: String = "") {
    web?.callAsyncJavaScript(
      "window.paperTree.correct(word, replacement)",
      arguments: ["word": word, "replacement": replacement], in: nil, in: .page,
      completionHandler: nil)
  }
}
