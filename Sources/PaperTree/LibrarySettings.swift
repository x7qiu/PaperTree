import PaperTreeCore
import SwiftUI
import UniformTypeIdentifiers

struct LibrarySettings: View {
  @EnvironmentObject private var store: Store
  @Environment(\.dismiss) private var dismiss
  let hasEdits: Bool
  @ViewState private var statistics: LibraryStatistics?
  @ViewState private var scanError: String?
  @ViewState private var revision = 0
  @ViewState private var result: String?
  @ViewState private var backup: URL?
  @ViewState private var failure: String?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 17) {
        location
        if store.library != nil {
          if store.transferring {
            HStack {
              ProgressView().controlSize(.small)
              Text(store.progress)
            }.foregroundStyle(Color.mutedInk)
          } else if let result {
            HStack {
              Label(result, systemImage: "checkmark.circle.fill")
                .lineLimit(2)
              Spacer()
              if let backup {
                Button("Reveal ZIP") { NSWorkspace.shared.activateFileViewerSelecting([backup]) }
              }
            }.foregroundStyle(Color.pine)
          }
          statisticsSection
        }
      }.padding(.horizontal, 24).padding(.vertical, 18)
    }
    .task(id: revision) {
      guard let library = store.library else { return }
      statistics = nil
      scanError = nil
      do {
        let scan = try await Task.detached(priority: .utility) { try LibraryStatistics(library) }
          .value
        if !Task.isCancelled && store.library === library { statistics = scan }
      } catch {
        if !Task.isCancelled { scanError = error.localizedDescription }
      }
    }
    .alert(
      "Library transfer",
      isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
    ) {
      Button("OK") { failure = nil }
    } message: {
      Text(failure ?? "")
    }
  }

  private var location: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("Library location").font(.headline)
        Spacer()
        if let lib = store.library {
          Button("Show in Finder") { NSWorkspace.shared.open(lib.root) }
            .buttonStyle(.link)
        }
      }
      HStack(spacing: 10) {
        Image(systemName: "folder.fill").font(.title2).foregroundStyle(Color.pine)
        Text(store.library?.root.path ?? "No library open").textSelection(.enabled)
          .lineLimit(2).truncationMode(.middle)
          .help(store.library?.root.path ?? "")
        Spacer(minLength: 0)
      }.padding(12).background(Color.sage, in: RoundedRectangle(cornerRadius: 9))
      HStack(spacing: 8) {
        Button("Choose Library…") {
          dismiss()
          store.chooseLibrary()
        }
        Button("Move Library…") { chooseMove() }.disabled(store.library == nil)
        Button {
          chooseBackup()
        } label: {
          Label("Backup Library…", systemImage: "archivebox")
        }.disabled(store.library == nil)
      }.buttonStyle(LibraryButtonStyle())
        .disabled(!store.progress.isEmpty || hasEdits)
      Text(
        hasEdits
          ? "Save or cancel your settings edits before transferring or switching libraries."
          : "Backups include PDFs, notes and revision history. To restore a backup, unzip it and choose the extracted library folder."
      )
      .font(.caption).foregroundStyle(Color.mutedInk).fixedSize(horizontal: false, vertical: true)
    }
  }

  private var statisticsSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("Library Statistics").font(.headline)
        Spacer()
        Button {
          revision += 1
        } label: {
          Label("Refresh", systemImage: "arrow.clockwise")
        }.buttonStyle(.link).disabled(store.transferring)
      }
      if let stats = statistics {
        Grid(horizontalSpacing: 0, verticalSpacing: 15) {
          GridRow {
            metric("Active papers", stats.papers.formatted())
            metric("In Trash", stats.trash.formatted())
            metric(
              "Library size",
              ByteCountFormatter.string(fromByteCount: stats.bytes, countStyle: .file))
          }
          Divider().gridCellUnsizedAxes(.horizontal)
          GridRow {
            metric("Metadata only", stats.metadataOnly.formatted()).help(
              "Records without an attached PDF, including those in Trash.")
            metric("Missing PDFs", stats.missing.formatted(), issue: stats.missing > 0)
            metric("Broken records", stats.broken.formatted(), issue: stats.broken > 0)
          }
        }.padding(14).background(Color.paperField, in: RoundedRectangle(cornerRadius: 10))
          .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.pine.opacity(0.16)) }
        Text("File checks and library size include papers in Trash.").font(.caption)
          .foregroundStyle(Color.mutedInk)
        if stats.problems.isEmpty {
          Label("No missing PDFs or broken records found.", systemImage: "checkmark.circle")
            .font(.callout).foregroundStyle(Color.pine)
        } else {
          LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(stats.problems) { problem in
              HStack {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Color.amber)
                VStack(alignment: .leading, spacing: 3) {
                  Text(problem.title).lineLimit(1).help(problem.title)
                  Text(problem.reason).font(.caption).foregroundStyle(Color.mutedInk).textSelection(
                    .enabled)
                }
                Spacer()
                Button("Show in Finder") {
                  NSWorkspace.shared.activateFileViewerSelecting([problem.id])
                }.controlSize(.small).fixedSize()
              }
            }
          }
        }
      } else if let scanError {
        Label(scanError, systemImage: "exclamationmark.triangle").foregroundStyle(Color.amber)
      } else {
        HStack {
          ProgressView().controlSize(.small)
          Text("Checking library files…")
        }
      }
    }
  }

  private func metric(_ label: String, _ value: String, issue: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(value).font(.title2.weight(.semibold)).monospacedDigit()
        .foregroundStyle(issue ? Color.amber : Color.forestInk)
      Text(label).font(.callout).foregroundStyle(Color.mutedInk)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  private func chooseMove() {
    guard let lib = store.library else { return }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.prompt = "Choose Destination"
    panel.message =
      "Choose where to create the “\(lib.root.lastPathComponent)” folder. Save and close open PDFs and let sync finish first."
    guard panel.runModal() == .OK, let parent = panel.url else { return }
    let destination = parent.appendingPathComponent(lib.root.lastPathComponent, isDirectory: true)
    let alert = NSAlert()
    alert.messageText = "Move this library?"
    alert.informativeText = """
      From  \(lib.root.path)
      To  \(destination.path)

      PaperTree will verify and open the new copy before sending the original folder to Trash. If the original is synced, its removal will sync to other devices.
      """
    alert.addButton(withTitle: "Move Library")
    alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    start(.move, destination)
  }

  private func chooseBackup() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.zip]
    panel.canCreateDirectories = true
    panel.title = "Backup Library"
    panel.message =
      "Save open PDFs first. Choose a new ZIP file outside the library. The archive includes Trash and previous revisions."
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HHmmss"
    panel.nameFieldStringValue = "PaperTree Backup " + formatter.string(from: Date()) + ".zip"
    guard panel.runModal() == .OK, let destination = panel.url else { return }
    start(.backup, destination)
  }

  private func start(_ operation: Store.Transfer, _ destination: URL) {
    result = nil
    backup = nil
    Task {
      do {
        try await store.transfer(operation, to: destination)
        if operation == .backup {
          backup = destination
          result = "Backup verified · " + destination.lastPathComponent
        } else {
          result = "Library moved. The original is in Trash."
        }
      } catch { failure = error.localizedDescription }
      revision += 1
    }
  }
}
