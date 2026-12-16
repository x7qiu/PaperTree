import PaperTreeCore
import SwiftUI

struct ImportReview {
  enum Choice {
    case keep, skipRemaining, separate
    case replace(updateDetails: Bool)
  }
  let match: ImportMatch
  let incoming: Paper
  let url: URL
  let isPDF: Bool
  let hasMore: Bool
  let collection: String?

  private var reason: String {
    switch match.reason {
    case .originalFile: "Matches the PDF originally imported"
    case .doi: "Matching DOI · " + incoming.doi
    case .arxiv: "Matching arXiv ID · " + incoming.arxiv
    case .title: "Matching title only. Check that these are the same paper."
    }
  }

  @MainActor func makeAlert() -> NSAlert {
    let old = match.existing
    let alert = NSAlert()
    alert.messageText =
      old.trashed
      ? "This paper is in Trash"
      : match.reason == .title
        ? "A paper with this title is already in your library"
        : "This paper is already in your library"
    alert.informativeText = reason
    let replacing = isPDF && !old.file.isEmpty
    let action = !isPDF ? "Replace Details" : replacing ? "Replace PDF" : "Attach PDF"
    let keep = old.trashed ? "Keep in Trash" : "Keep Existing"
    alert.addButton(withTitle: keep)
    alert.addButton(withTitle: old.trashed ? "Restore & " + action : action)
    if match.reason == .title { alert.addButton(withTitle: "Import Separately") }
    if hasMore { alert.addButton(withTitle: "Skip Remaining Duplicates") }
    let comparison = NSHostingView(rootView: ImportComparison(review: self))
    comparison.frame.size = comparison.fittingSize
    alert.accessoryView = comparison
    if isPDF,
      match.replacement(from: incoming, updateDetails: true, folder: nil)
        != match.replacement(from: incoming, updateDetails: false, folder: nil)
    {
      alert.showsSuppressionButton = true
      alert.suppressionButton?.title = "Also update details from the incoming PDF"
      alert.suppressionButton?.state = .off
    }
    return alert
  }

  @MainActor func ask() -> Choice {
    let alert = makeAlert()
    let choice = alert.runModal()
    switch choice {
    case .alertSecondButtonReturn:
      return .replace(updateDetails: !isPDF || alert.suppressionButton?.state == .on)
    case .alertThirdButtonReturn where match.reason == .title: return .separate
    default:
      if hasMore
        && choice.rawValue == NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
          + alert.buttons.count - 1
      {
        return .skipRemaining
      }
      return .keep
    }
  }
}

struct ImportComparison: View {
  let review: ImportReview

  private var explanation: String {
    if !review.isPDF {
      return
        "Only supplied bibliographic fields will change. Your PDF, notes, tags, collections and citation key stay intact."
    }
    if review.match.existing.file.isEmpty {
      return
        "This record has no PDF. Attaching the new file keeps your notes, tags and collections."
    }
    return
      "Save and close the current PDF first. Its highlights stay with the old PDF in History. Your notes, tags and collections carry over."
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      VStack(alignment: .leading, spacing: 9) {
        entry(
          review.match.existing, label: review.match.existing.trashed ? "In Trash" : "In library",
          filename: review.match.existing.file)
        Divider()
        entry(review.incoming, label: "Incoming", filename: review.url.lastPathComponent)
      }.padding(12).background(Color.paperField, in: RoundedRectangle(cornerRadius: 10))
      Text(explanation).font(.callout)
      if let collection = review.collection, !review.match.existing.trashed {
        Text("Keep Existing also adds the library copy to “\(collection)”.").font(.caption)
      }
    }
    .foregroundStyle(Color.forestInk)
    .frame(width: 360, alignment: .leading).fixedSize(horizontal: false, vertical: true)
  }

  private func entry(_ paper: Paper, label: String, filename: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(label).font(.caption.weight(.semibold)).foregroundStyle(Color.pine)
      Text(verbatim: paper.title).font(.body.weight(.medium)).lineLimit(3).help(paper.title)
      let details = [paper.first, paper.year, paper.venue].filter { !$0.isEmpty }.joined(
        separator: " · ")
      if !details.isEmpty { Text(verbatim: details).lineLimit(2).font(.caption) }
      if !filename.isEmpty {
        Text(verbatim: filename).foregroundStyle(Color.mutedInk).font(.caption).lineLimit(1)
          .truncationMode(.middle).help(filename)
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
