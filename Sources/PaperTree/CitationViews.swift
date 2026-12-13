import PaperTreeCore
import SwiftUI

struct CitationRefreshButton: View {
  @EnvironmentObject var s: Store
  var body: some View {
    Button {
      if s.updatingCounts { s.cancelCounts() } else { s.refreshCounts() }
    } label: {
      Label(
        s.updatingCounts ? "Stop Refresh" : "Refresh Citations",
        systemImage: s.updatingCounts ? "stop.circle" : "arrow.clockwise")
    }
    .disabled(!s.updatingCounts && (s.library == nil || s.activePapers.isEmpty))
    .help(
      s.updatingCounts
        ? "Stop updating citation counts"
        : "Refresh citation counts for all active papers. Sends only identifiers to OpenAlex.")
  }
}

struct CitationSummaryBar: View {
  @EnvironmentObject var s: Store
  var body: some View {
    let known = s.activePapers.compactMap { s.citations[$0.id] }
    HStack(spacing: 9) {
      if s.updatingCounts { ProgressView().controlSize(.small) }
      if !s.citationNotice.isEmpty {
        Text(s.citationNotice).fixedSize(horizontal: false, vertical: true)
        Spacer()
        if !s.updatingCounts {
          Button {
            s.citationNotice = ""
          } label: {
            Label("Dismiss", systemImage: "xmark").labelStyle(.iconOnly)
          }.buttonStyle(.plain).help("Dismiss citation update")
        }
      } else {
        Text("OpenAlex · \(known.count) of \(s.activePapers.count) matched").fontWeight(.medium)
        Spacer()
        if let latest = known.map(\.updated).max() {
          Text("Last update " + latest.formatted(date: .abbreviated, time: .shortened))
        } else {
          Text("Refresh citations to rank papers.")
        }
      }
    }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.vertical, 8)
      .background(Color.paperPanel)
  }
}

struct CitationCountCell: View {
  let record: CitationSnapshot?
  let maximum: Int?
  var body: some View {
    let leader = record != nil && record?.work.count == maximum
    HStack(spacing: 4) {
      if leader { Image(systemName: "trophy.fill").foregroundStyle(Color.amber) }
      Text(record?.work.count.formatted() ?? "—").fontWeight(leader ? .bold : .regular)
        .monospacedDigit()
    }
    .lineLimit(1).minimumScaleFactor(0.8)
    .help(
      record.map {
        (leader ? "Most cited among matched papers. " : "") + "OpenAlex · " + $0.updated.formatted()
      } ?? "No citation data yet. Use Refresh Citations or Find Match.")
  }
}

struct CitationLinks: View {
  @EnvironmentObject var s: Store
  let paper: Paper
  var body: some View {
    let item = s.citations[paper.id]
    VStack(alignment: .leading, spacing: 7) {
      HStack {
        Button("References" + (item.map { "  " + $0.work.referenceCount.formatted() } ?? "")) {
          s.panel = .citations(paper.id, .references)
        }
        Spacer()
        Button("Cited by" + (item.map { "  " + $0.work.count.formatted() } ?? "")) {
          s.panel = .citations(paper.id, .citing)
        }
      }.buttonStyle(.plain).foregroundStyle(Color.pine).font(.callout.weight(.semibold))
      if let item {
        HStack {
          Text("OpenAlex · " + item.updated.formatted(date: .abbreviated, time: .omitted))
          Spacer()
          if item.work.count == s.mostCitedCount && !paper.trashed {
            Label("Most cited", systemImage: "trophy.fill").foregroundStyle(Color.pine)
          }
        }.font(.caption).foregroundStyle(Color.mutedInk)
      } else if paper.citationDOI == nil {
        Button("Find Match…") { s.panel = .citations(paper.id, .references) }.controlSize(.small)
      }
    }
  }
}

struct CitationBrowser: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) private var dismiss
  let id: UUID
  @ViewState private var direction: CitationDirection
  @ViewState private var matching = false
  @ViewState private var query = ""
  @ViewState private var candidates = [TitleMatch]()
  @ViewState private var message = ""
  @ViewState private var job: Task<Void, Never>?
  @ViewState private var search = ""
  @ViewState private var localOnly = false
  private let service = OpenAlex()

  init(id: UUID, direction: CitationDirection) {
    self.id = id
    _direction = State(initialValue: direction)
  }

  private var snapshot: CitationSnapshot? { s.citations[id] }
  private var busy: Bool { job != nil || s.updatingCounts }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let p = s.papers[id] {
        VStack(alignment: .leading, spacing: 11) {
          HStack {
            Text("CITATIONS").font(.caption.weight(.semibold)).tracking(1).foregroundStyle(
              .secondary)
            Spacer()
            if busy { ProgressView().controlSize(.small) }
            if let url = snapshot?.work.url { Link("OpenAlex ↗", destination: url) }
            if !matching {
              Button("Find Match…") {
                matching = true
                query = p.title
                message = ""
                candidates = []
              }.disabled(busy)
              Button {
                refresh(p)
              } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
              }
              .disabled(busy || (snapshot == nil && p.citationDOI == nil))
              .help("Refresh counts and the first page of both lists from OpenAlex")
            }
            Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
          }
          Text(p.title).font(.title3.bold()).lineLimit(2).textSelection(.enabled)
          if let item = snapshot, !matching {
            if item.work.title.canonical != p.title.canonical {
              Text("Matched to " + item.work.title).lineLimit(2).foregroundStyle(.secondary)
                .textSelection(.enabled)
            }
            HStack {
              Text("\(item.work.referenceCount.formatted()) references")
              Text("·")
              Text("\(item.work.count.formatted()) citations")
              if let score = item.work.fwci, score.isFinite, score >= 0 {
                Text("·")
                Text("FWCI " + score.formatted(.number.precision(.fractionLength(2))))
                  .help(
                    "Field-weighted citation impact. 1.00 is the expected citation rate for the same field, publication year and work type."
                  )
              }
              Spacer()
              Text(item.updated.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(
                .secondary)
            }.font(.callout)
          }
          if !message.isEmpty {
            Text(message).foregroundStyle(.orange).font(.callout).textSelection(.enabled)
          }
        }.padding(18)
        Divider()
        if matching || (snapshot == nil && p.citationDOI == nil) {
          matchView(p)
        } else if let item = snapshot {
          listView(item, paper: p)
        } else {
          VStack(spacing: 12) {
            Image(systemName: "books.vertical").font(.largeTitle).foregroundStyle(.secondary)
            Text("Find this paper on OpenAlex").font(.headline)
            Text(p.citationDOI ?? "").textSelection(.enabled)
            Text("Send this identifier to fetch references and citing papers.").foregroundStyle(
              .secondary)
            Button("Load Citations") { refresh(p) }.buttonStyle(.borderedProminent).disabled(busy)
          }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      } else {
        Button("Close") { dismiss() }.padding()
      }
    }
    .frame(width: 705, height: 575).background(Color.parchment)
    .onAppear {
      guard let p = s.papers[id] else { return }
      query = p.title
      matching = snapshot == nil && p.citationDOI == nil
    }
    .onDisappear { job?.cancel() }
    .onChange(of: direction) { _, _ in
      search = ""
      localOnly = false
    }
  }

  private func matchView(_ paper: Paper) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Match this paper").font(.headline)
      Text(
        "Search by title on Crossref or enter a DOI, arXiv ID or OpenAlex work ID. This match stays on this Mac. Your paper metadata won’t change."
      )
      .foregroundStyle(.secondary)
      HStack {
        TextField("Title or identifier", text: $query).textFieldStyle(.roundedBorder)
          .onSubmit { if !busy && !query.clean.isEmpty { find(paper) } }
          .onChange(of: query) { _, _ in
            candidates = []
            message = ""
          }
          .disabled(busy)
        Button("Search") { find(paper) }.disabled(busy || query.clean.isEmpty)
        if snapshot != nil || paper.citationDOI != nil {
          Button("Cancel") {
            matching = false
            message = ""
          }.disabled(busy)
        }
      }
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 12) {
          ForEach(candidates) { result in
            HStack {
              VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: result.title).fontWeight(.medium)
                Text(verbatim: result.subtitle).foregroundStyle(.secondary)
                Text(verbatim: result.id).font(.caption).textSelection(.enabled)
              }
              Spacer()
              Button("Use Match") { refresh(paper, identifier: result.id) }.disabled(busy)
            }
            Divider()
          }
        }
      }
    }.padding(18)
  }

  private func listView(_ item: CitationSnapshot, paper: Paper) -> some View {
    VStack(spacing: 0) {
      HStack {
        Picker("Direction", selection: $direction) {
          ForEach(CitationDirection.allCases, id: \.self) { d in Text(d.rawValue).tag(d) }
        }.labelsHidden().pickerStyle(.segmented).frame(width: 205)
        TextField("Search loaded papers", text: $search).textFieldStyle(.roundedBorder)
        Toggle("In my library", isOn: $localOnly)
      }.padding(.horizontal, 18).padding(.vertical, 12)
      if let page = item[direction] {
        let matches = localMatches()
        let rows = page.works.filter { work in
          if localOnly && localID(work, matches) == nil { return false }
          return search.clean.isEmpty
            || (work.title + " " + work.subtitle + " " + (work.doi ?? ""))
              .localizedCaseInsensitiveContains(search.clean)
        }
        HStack {
          Text(
            "\(page.works.count.formatted()) of \(page.total.formatted()) linked works · Most cited first"
          )
          Spacer()
          Text("List updated " + page.updated.formatted(date: .abbreviated, time: .shortened))
        }.font(.caption).foregroundStyle(Color.mutedInk).padding(.horizontal, 18).padding(
          .bottom, 10)
        Divider()
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            if rows.isEmpty {
              Text(
                page.total == 0
                  ? "OpenAlex returned no linked works." : "No matches in the loaded pages."
              )
              .foregroundStyle(.secondary).padding(20)
            }
            ForEach(rows) { work in
              HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                  Link(destination: work.url) {
                    Text(verbatim: work.title).fontWeight(.medium).multilineTextAlignment(.leading)
                  }
                  Text(verbatim: work.subtitle).foregroundStyle(.secondary).font(.callout)
                    .lineLimit(2)
                }
                Spacer()
                if let local = localID(work, matches) {
                  Button("In Library") {
                    s.source = .all
                    s.filter = Filter()
                    s.selection = [local]
                    dismiss()
                  }.controlSize(.small)
                }
                Text(work.count.formatted()).monospacedDigit().foregroundStyle(.secondary).help(
                  "Citations on OpenAlex")
              }.padding(.vertical, 12)
              Divider()
            }
          }.padding(.horizontal, 18)
        }.id(direction)
        Divider()
        HStack {
          Text(
            localOnly
              ? "Matches use identifiers from loaded pages."
              : "Only linked works are listed. Totals can differ."
          ).foregroundStyle(.secondary).font(.caption)
          Spacer()
          if page.hasMore {
            Button("Load More") { loadPage(item, paper: paper, number: page.number + 1) }.disabled(
              busy)
          } else if page.works.count < page.total {
            Link("View on OpenAlex ↗", destination: item.work.url)
          }
        }.padding(14)
      } else {
        VStack(spacing: 12) {
          Text(direction == .references ? "Papers this work cites" : "Papers that cite this work")
            .font(.headline)
          Button(direction == .references ? "Load References" : "Load Citing Papers") {
            loadPage(item, paper: paper, number: 1)
          }
          .disabled(busy).buttonStyle(.borderedProminent)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
  }

  private func localMatches() -> [String: UUID] {
    var result = [String: UUID]()
    for p in s.activePapers where p.id != id {
      if let cached = s.citations[p.id] {
        result[cached.work.id] = p.id
        if let doi = cached.work.doi { result[doi] = p.id }
      } else if let doi = p.citationDOI {
        result[doi] = p.id
      }
    }
    return result
  }
  private func localID(_ work: CitationWork, _ matches: [String: UUID]) -> UUID? {
    matches[work.id] ?? work.doi.flatMap { matches[$0] }
  }

  private func run(_ operation: @escaping @MainActor () async throws -> Void) {
    guard !busy else { return }
    message = ""
    job = Task {
      defer { job = nil }
      do { try await operation() } catch {
        if !Task.isCancelled { message = error.localizedDescription }
      }
    }
  }

  private func find(_ p: Paper) {
    let value = query.clean
    var candidate = Paper()
    candidate.doi = value
    candidate.arxiv = value
    if candidate.citationDOI != nil || value.match(#"(?i)^(?:https://openalex.org/)?W\d+$"#) != nil
    {
      refresh(p, identifier: value)
    } else {
      run {
        candidates = try await service.find(title: value)
        if candidates.isEmpty { message = "No matches. Try a shorter title or an identifier." }
      }
    }
  }

  private func refresh(_ p: Paper, identifier: String? = nil) {
    guard let key = identifier ?? snapshot?.work.id ?? p.citationDOI else {
      matching = true
      return
    }
    run {
      let work = try await service.lookup(key)
      try Task.checkCancellation()
      var updated = CitationSnapshot(paper: p, work: work, previous: snapshot)
      try s.saveCitations(updated, for: p)
      matching = false
      search = ""
      localOnly = false
      for list in [direction, direction == .references ? CitationDirection.citing : .references] {
        let page = try await service.list(list, for: work)
        try Task.checkCancellation()
        updated[list] = page
        try s.saveCitations(updated, for: p)
      }
    }
  }

  private func loadPage(_ item: CitationSnapshot, paper: Paper, number: Int) {
    let list = direction
    run {
      let page = try await service.list(list, for: item.work, page: number)
      try Task.checkCancellation()
      var updated = item
      updated[list] = item[list]?.appending(page) ?? page
      try s.saveCitations(updated, for: paper)
    }
  }
}
