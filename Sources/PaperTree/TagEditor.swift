import PaperTreeCore
import SwiftUI

/// Lay out tag chips at their natural width, wrapping whole chips onto new lines.
struct TagFlow: Layout {
  var spacing: CGFloat = 8

  private func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], height: CGFloat)
  {
    var x: CGFloat = 0
    var y: CGFloat = 0
    var bottom: CGFloat = 0
    var frames = [CGRect]()
    for view in subviews {
      let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
      if x > 0 && x + size.width > width {
        x = 0
        y = bottom + spacing
      }
      let frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
      frames.append(frame)
      x = frame.maxX + spacing
      bottom = max(bottom, frame.maxY)
    }
    return (frames, bottom)
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width =
      proposal.width.flatMap { $0.isFinite ? $0 : nil }
      ?? subviews.reduce(CGFloat.zero) { $0 + $1.sizeThatFits(.unspecified).width + spacing }
    return CGSize(width: width, height: arrange(subviews, width: width).height)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let layout = arrange(subviews, width: bounds.width)
    for (view, frame) in zip(subviews, layout.frames) {
      view.place(
        at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
        anchor: .topLeading, proposal: ProposedViewSize(frame.size))
    }
  }
}

struct TagEditor: View {
  @EnvironmentObject private var s: Store
  @Environment(\.dismiss) private var dismiss
  @ViewState private var draft = TagAssignments()
  @ViewState private var query = ""
  @ViewState private var entry = ""
  @ViewState private var color = 0
  @ViewState private var newColors = [String: Int]()
  @ViewState private var dropBounds = CGRect.zero
  @GestureState private var drag: (tag: String, location: CGPoint)?
  private var targeted: Bool { drag.map { dropBounds.contains($0.location) } ?? false }

  var body: some View {
    let papers = s.selected
    let library = s.tags
    let all = draft.available(in: library, selected: papers)
    let counts = draft.counts(for: papers)
    let applied = all.filter { counts[$0.canonical] != nil }
    let matches = all.filter { query.clean.isEmpty || $0.canonical.contains(query.canonical) }
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Manage Tags").font(.title2.bold()).foregroundStyle(Color.forestInk)
        Spacer()
        Text(papers.count == 1 ? "1 paper" : "\(papers.count) papers")
          .font(.callout.weight(.medium)).foregroundStyle(Color.pine)
          .padding(.horizontal, 10).padding(.vertical, 4).background(
            Color.pine.opacity(0.1), in: Capsule())
      }
      dropArea(applied: applied, counts: counts)
      HStack {
        Text("All tags").font(.headline)
        Text(query.clean.isEmpty ? "\(all.count)" : "\(matches.count) of \(all.count)")
          .foregroundStyle(Color.mutedInk).monospacedDigit()
        Spacer()
        HStack(spacing: 6) {
          Image(systemName: "magnifyingglass").foregroundStyle(Color.mutedInk)
          TextField("Find a tag", text: $query).textFieldStyle(.plain)
          if !query.isEmpty {
            Button {
              query = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.plain).help("Clear search")
          }
        }.padding(.horizontal, 9).frame(width: 198, height: 28)
          .background(Color.paperField, in: RoundedRectangle(cornerRadius: 8))
          .overlay { RoundedRectangle(cornerRadius: 8).stroke(Color.pine.opacity(0.2)) }
      }
      ScrollView {
        TagFlow {
          ForEach(matches, id: \.self) { tag in
            let count = counts[tag.canonical] ?? 0
            let onAll = count == papers.count
            let icon = onAll ? "checkmark" : (count == 0 ? "plus" : "minus")
            chip(tag, symbol: icon)
              .contentShape(Capsule())
              .gesture(assignmentGesture(for: tag))
              .help(
                onAll
                  ? "Already on all selected papers"
                  : "Drag or click to add “\(tag)” to all selected papers"
              )
              .accessibilityElement(children: .ignore)
              .accessibilityLabel("Add \(tag)")
              .accessibilityValue("\(count) of \(papers.count) selected papers")
              .accessibilityAddTraits(.isButton)
              .accessibilityAction { draft.add(tag) }
          }
        }.padding(.trailing, 10)
      }
      .overlay {
        if matches.isEmpty {
          Text(all.isEmpty ? "Create your first tag below." : "No matching tags.")
            .foregroundStyle(Color.mutedInk)
        }
      }
      Divider()
      HStack(spacing: 10) {
        TextField("New tags, separated by commas", text: $entry)
          .textFieldStyle(.roundedBorder)
          .onSubmit { stageNewTags(existing: all) }
          .help("Put double quotes around names containing commas.")
        ForEach(Color.swatches.indices, id: \.self) { i in
          Button {
            color = i
          } label: {
            Circle().fill(Color.swatches[i]).frame(width: 18, height: 18)
              .overlay {
                if color == i {
                  Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                }
              }
          }.buttonStyle(.plain).help(
            "New tag color: "
              + ["Pine", "Indigo", "Amber", "Pink", "Blue", "Purple", "Teal", "Brown"][i])
        }
        Button("Add") { stageNewTags(existing: all) }
          .disabled(entry.tagList.isEmpty)
      }
      HStack {
        if counts.values.contains(where: { $0 < papers.count }) {
          Text("A fraction means only some papers have that tag.")
            .font(.caption).foregroundStyle(Color.mutedInk)
        }
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Save") {
          stageNewTags(existing: all)
          let used = draft.counts(for: papers)
          let colors = newColors.filter { used[$0.key] != nil && s.catalog.colors[$0.key] == nil }
          if !colors.isEmpty {
            s.configure { $0.colors.merge(colors) { current, _ in current } }
          }
          for var p in papers {
            let tags = draft.applying(to: p.tags)
            if p.tags != tags {
              p.tags = tags
              if !s.save(p) { break }
            }
          }
          dismiss()
        }.buttonStyle(LibraryButtonStyle(prominent: true)).disabled(papers.isEmpty)
      }
    }
    .padding(22).frame(width: 708, height: 578).background(Color.paperPanel)
    .overlay(alignment: .topLeading) {
      if let drag {
        GeometryReader { area in
          let left = drag.location.x > area.size.width / 2
          SidebarDragPreview(
            name: drag.tag, color: tagColor(drag.tag), hint: targeted ? "Add to selection" : nil
          )
          .frame(width: area.size.width, alignment: left ? .trailing : .leading)
          .offset(
            x: left ? drag.location.x - area.size.width - 4 : drag.location.x + 4,
            y: min(drag.location.y + 4, area.size.height - 70))
        }.allowsHitTesting(false)
      }
    }
    .coordinateSpace(name: "tagEditor")
  }

  // The two scroll views share one coordinate space. A drag stays local to
  // this sheet, so dropping a tag never reinterprets it as a text field.
  private func assignmentGesture(for tag: String) -> some Gesture {
    DragGesture(minimumDistance: 4, coordinateSpace: .named("tagEditor"))
      .updating($drag) { value, state, _ in state = (tag, value.location) }
      .onEnded { value in
        if dropBounds.contains(value.location) { draft.add(tag) }
      }
      .exclusively(before: TapGesture().onEnded { draft.add(tag) })
  }

  private func dropArea(applied: [String], counts: [String: Int]) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("Assigned tags").font(.headline)
        Spacer()
        Text(targeted ? "Release to add" : "Drag tags here or click them below.")
          .foregroundStyle(Color.mutedInk).font(.callout)
      }
      ScrollView {
        TagFlow {
          ForEach(applied, id: \.self) { tag in
            let count = counts[tag.canonical] ?? 0
            Button {
              draft.remove(tag)
            } label: {
              chip(
                tag, symbol: "xmark",
                detail: count < s.selection.count ? "\(count)/\(s.selection.count)" : nil)
            }.buttonStyle(.plain)
              .help("Remove “\(tag)” from the selected papers")
              .accessibilityLabel("Remove \(tag)")
          }
        }.padding(.trailing, 8)
      }.frame(height: 67)
        .overlay {
          if applied.isEmpty {
            Label("Drop tags here", systemImage: "tag").foregroundStyle(Color.mutedInk)
              .allowsHitTesting(false)
          }
        }
    }
    .padding(14)
    .background(
      targeted ? Color.pine.opacity(0.14) : Color.paperField, in: RoundedRectangle(cornerRadius: 12)
    )
    .overlay {
      RoundedRectangle(cornerRadius: 12).stroke(
        Color.pine.opacity(targeted ? 1 : 0.46),
        style: StrokeStyle(lineWidth: targeted ? 2 : 1, dash: [6, 4])
      ).allowsHitTesting(false)
    }
    .background {
      GeometryReader { geometry in
        Color.clear.onChange(of: geometry.frame(in: .named("tagEditor")), initial: true) {
          _, bounds in dropBounds = bounds
        }
      }
    }
  }

  private func tagColor(_ tag: String) -> Color {
    newColors[tag.canonical].map { Color.swatches[$0] } ?? s.color(tag)
  }

  private func chip(_ tag: String, symbol: String, detail: String? = nil) -> some View {
    let tint = tagColor(tag)
    return HStack(spacing: 6) {
      Text(verbatim: tag).font(.callout.weight(.medium)).lineLimit(1)
      if let detail { Text(detail).font(.caption.monospacedDigit()) }
      Image(systemName: symbol).font(.caption2.bold())
    }
    .padding(.horizontal, 10).frame(height: 28).foregroundStyle(tint)
    .background(tint.opacity(0.12), in: Capsule())
    .overlay { Capsule().strokeBorder(tint.opacity(symbol == "checkmark" ? 0.42 : 0.12)) }
  }

  private func stageNewTags(existing: [String]) {
    for name in entry.tagList {
      if let tag = existing.first(where: { $0.canonical == name.canonical }) {
        draft.add(tag)
      } else {
        newColors[name.canonical] = color
        draft.add(name)
      }
    }
    entry = ""
  }
}
