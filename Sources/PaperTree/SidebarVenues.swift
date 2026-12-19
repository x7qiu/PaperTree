import PaperTreeCore
import SwiftUI

struct SidebarCount: View {
  let count: Int
  var body: some View {
    Text(count.formatted()).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
      .fixedSize().accessibilityLabel(count == 1 ? "1 paper" : "\(count) papers")
  }
}

struct SidebarVenues: View {
  @EnvironmentObject private var s: Store
  @ViewState private var expanded = Set<String>()

  var body: some View {
    let groups = s.overview.venues
    if groups.isEmpty { Text("No venues yet").font(.caption).foregroundStyle(.secondary) }
    ForEach(groups) { group in
      HStack(spacing: 6) {
        SidebarDisclosure(name: group.label, collapsed: !expanded.contains(group.id)) {
          if !expanded.insert(group.id).inserted { expanded.remove(group.id) }
        }.frame(width: 16, height: 22)
        Text(verbatim: group.label).lineLimit(1)
        Spacer(minLength: 3)
        SidebarCount(count: group.count)
      }
      .contentShape(Rectangle())
      .tag(Source.venue(group.id, year: nil))
      .help(group.label)
      .contextMenu { Button("Manage Venues…") { s.panel = .venues } }
      if expanded.contains(group.id) {
        ForEach(group.years, id: \.self) { year in
          HStack(spacing: 6) {
            Image(systemName: "calendar").font(.caption).foregroundStyle(.secondary)
            Text(verbatim: VenueGroup.yearLabel(year)).lineLimit(1)
            Spacer(minLength: 3)
            SidebarCount(count: group.yearCounts[year] ?? 0)
          }.padding(.leading, 24).contentShape(Rectangle())
            .tag(Source.venue(group.id, year: year))
        }
      }
    }
    .onChange(of: s.library?.root) { expanded.removeAll() }
  }
}

/// Each rule is keyed by the exact saved spelling. Renaming a display group
/// never rewrites a paper, its file name or its exported citation.
struct VenueManager: View {
  @EnvironmentObject private var s: Store
  @Environment(\.dismiss) private var dismiss
  @ViewState private var query = ""
  @ViewState private var edits = [String: String]()

  private func label(_ raw: String) -> String {
    edits[raw] ?? s.catalog.venueName(raw)
  }

  var body: some View {
    let names = s.overview.rawVenues
    let filtered = names.keys.filter {
      query.clean.isEmpty || $0.canonical.contains(query.canonical)
        || s.catalog.venueName($0).canonical.contains(query.canonical)
    }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    VStack(alignment: .leading, spacing: 12) {
      Text("Manage Venues").font(.title2.bold())
      Text(
        "Give matching venues the same display name to group them. Your original paper details and BibTeX stay unchanged."
      ).foregroundStyle(Color.mutedInk).fixedSize(horizontal: false, vertical: true)
      TextField("Find a venue", text: $query).textFieldStyle(.roundedBorder)
      HStack {
        Text("Saved venue")
        Spacer()
        Text("Display as").frame(width: 228, alignment: .leading)
      }.font(.caption.weight(.semibold)).foregroundStyle(Color.mutedInk).padding(.horizontal, 14)
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(filtered, id: \.self) { raw in
            HStack(spacing: 10) {
              VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: raw).lineLimit(2).help(raw)
                let count = names[raw] ?? 0
                Text(count == 1 ? "1 paper" : "\(count) papers").font(.caption).foregroundStyle(
                  Color.mutedInk)
              }.frame(maxWidth: .infinity, alignment: .leading)
              TextField(
                "Display name", text: Binding(get: { label(raw) }, set: { edits[raw] = $0 })
              )
              .textFieldStyle(.roundedBorder).frame(width: 187)
              .accessibilityLabel("Display name for " + raw)
              Menu {
                Button("Use Original Name") { edits[raw] = raw }
                Button("Use Automatic Name") { edits[raw] = VenueNames.automatic(raw) }
              } label: {
                Image(systemName: "ellipsis.circle")
              }
              .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
              .accessibilityLabel("Name options for " + raw)
            }.padding(.vertical, 10).padding(.horizontal, 14)
            Divider()
          }
        }
      }.background(Color.paperField, in: RoundedRectangle(cornerRadius: 9))
        .overlay {
          if filtered.isEmpty {
            Text(names.isEmpty ? "No saved venues yet" : "No matching venues").foregroundStyle(
              .secondary)
          }
        }
      HStack {
        if edits.values.contains(where: { $0.clean.isEmpty }) {
          Text("Enter a display name.").foregroundStyle(Color.amber)
        }
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Save") {
          if s.configure({ catalog in
            for (raw, display) in edits { catalog.setVenueName(raw, display: display) }
          }) {
            dismiss()
          }
        }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
          .disabled(
            edits.isEmpty || edits.values.contains(where: { $0.clean.isEmpty }) || s.transferring)
      }
    }.padding(20).frame(width: 585, height: 520).background(Color.paperPanel).foregroundStyle(
      Color.forestInk)
  }
}
