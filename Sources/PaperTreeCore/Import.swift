import Foundation

/// A title alone is a reason to ask, never a reason to merge automatically.
package struct ImportMatch {
  package enum Reason: Int {
    case title, arxiv, doi, originalFile
  }

  package let existing: Paper
  package let reason: Reason

  package static func find(in papers: [UUID: Paper], incoming: Paper) -> Self? {
    let doi = Metadata.identifiers(incoming.doi).0.canonical
    let arxiv = incoming.arxiv.components(separatedBy: "v").first ?? ""
    let title = incoming.title.canonical
    var best: Self?
    for paper in papers.values {
      let reason: Reason
      if !incoming.hash.isEmpty && incoming.hash == paper.hash {
        reason = .originalFile
      } else if !doi.isEmpty && doi == Metadata.identifiers(paper.doi).0.canonical {
        reason = .doi
      } else if !arxiv.isEmpty && arxiv == paper.arxiv.components(separatedBy: "v").first {
        reason = .arxiv
      } else if !title.isEmpty && title == paper.title.canonical {
        reason = .title
      } else {
        continue
      }
      if let best {
        if best.reason.rawValue > reason.rawValue { continue }
        if best.reason == reason {
          if best.existing.trashed != paper.trashed {
            if paper.trashed { continue }
          } else if best.existing.id.uuidString < paper.id.uuidString {
            continue
          }
        }
      }
      best = Self(existing: paper, reason: reason)
    }
    return best
  }

  package func replacement(from incoming: Paper, updateDetails: Bool, folder: UUID?) -> Paper {
    var paper = existing
    if updateDetails { paper.apply(incoming) }
    if let folder { paper.collections.insert(folder) }
    paper.trashed = false
    return paper
  }
}

extension Library {
  package func previousPDFs(_ id: UUID) -> URL {
    directory(id).appendingPathComponent("History/PDFs", isDirectory: true)
  }

  /// The hash stored in metadata describes the import, not subsequent annotations.
  /// Snapshot the actual file on disk and keep the paper's identity and filename.
  package func replacePDF(
    from source: URL, hash: String, for paper: Paper, expected: Data,
    originalStamp: Double
  ) throws -> (Paper, Data) {
    guard let destination = pdf(paper), try read(record(paper.id)) == expected,
      stamp(destination) == originalStamp
    else {
      throw Issue("The library copy changed. Review it and import again.")
    }
    let incoming = try Data(contentsOf: source)
    guard !hash.isEmpty, digest(incoming) == hash else {
      throw Issue("The incoming PDF changed. Import it again.")
    }
    let previous = try read(destination)
    let changed = previous != incoming
    if changed, let previous {
      let folder = previousPDFs(paper.id)
      try fm.createDirectory(at: folder, withIntermediateDirectories: true)
      let snapshot = folder.appendingPathComponent(digest(previous) + ".pdf")
      if !fm.fileExists(atPath: snapshot.path) {
        try previous.write(to: snapshot, options: .atomic)
      }
      guard try read(snapshot) == previous else {
        throw Issue("Could not verify the previous PDF in History. The existing PDF was kept.")
      }
    }
    if changed {
      guard stamp(destination) == originalStamp, try read(record(paper.id)) == expected else {
        throw Issue("The library copy changed. Review it and import again.")
      }
      try incoming.write(to: destination, options: .atomic)
    }
    var updated = paper
    updated.hash = hash
    do {
      let data = try write(updated, to: record(updated.id), expected: expected)
      return (updated, data)
    } catch {
      // Do not overwrite an edit made after the new PDF was installed.
      if changed, try read(destination) == incoming {
        if let previous {
          try previous.write(to: destination, options: .atomic)
        } else {
          try fm.removeItem(at: destination)
        }
      }
      throw error
    }
  }
}
