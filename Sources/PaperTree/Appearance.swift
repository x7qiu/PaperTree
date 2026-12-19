import SwiftUI

enum AppAppearance: String, CaseIterable {
  case system, light, dark

  var label: String {
    switch self {
    case .system: "System"
    case .light: "Light"
    case .dark: "Dark"
    }
  }

  // Clearing the override lets AppKit track the Mac's automatic changes again.
  var override: NSAppearance? {
    switch self {
    case .system: nil
    case .light: NSAppearance(named: .aqua)
    case .dark: NSAppearance(named: .darkAqua)
    }
  }
}

enum NoteFontSize {
  static let key = "noteFontSize"
  static let standard = 17
  static let range = 12...32
}

struct AppPreferences: View {
  @AppStorage(NoteFontSize.key) private var fontSize = NoteFontSize.standard
  @AppStorage("checkNoteSpelling") private var checkSpelling = true
  @Binding var selection: AppAppearance

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Appearance").font(.headline)
      HStack(spacing: 16) {
        ForEach(AppAppearance.allCases, id: \.self) { mode in
          Button {
            selection = mode
          } label: {
            VStack(spacing: 8) {
              AppearancePreview(mode: mode)
                .padding(4)
                .overlay {
                  RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(selection == mode ? Color.pine : .clear, lineWidth: 2.5)
                }
              HStack(spacing: 5) {
                Image(systemName: selection == mode ? "checkmark.circle.fill" : "circle")
                  .foregroundStyle(selection == mode ? Color.pine : Color.secondary)
                Text(mode.label)
              }
            }.contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel(mode.label)
          .accessibilityAddTraits(selection == mode ? .isSelected : [])
        }
      }
      Text(
        selection == .system
          ? "PaperTree follows your Mac’s appearance."
          : "Applies to all PaperTree windows on this Mac, across every library."
      )
      .font(.callout).foregroundStyle(Color.mutedInk)
      Divider()
      VStack(alignment: .leading, spacing: 8) {
        Text("Notes").font(.headline)
        HStack(spacing: 12) {
          Text("Font size")
          Spacer()
          Stepper(value: $fontSize, in: NoteFontSize.range) {
            Text("\(fontSize) px").monospacedDigit()
          }
          .fixedSize()
          .accessibilityLabel("Note font size")
          .accessibilityValue("\(fontSize) pixels")
          Button("Reset") { fontSize = NoteFontSize.standard }
            .disabled(fontSize == NoteFontSize.standard)
        }
        Text("Use ⌘+ and ⌘− in a note. Press ⌘0 to reset.")
          .font(.callout).foregroundStyle(Color.mutedInk)
          .padding(.bottom, 4)
        Toggle("Check spelling as I type", isOn: $checkSpelling)
        Text("Uses macOS spelling suggestions. Automatic correction stays off.")
          .font(.callout).foregroundStyle(Color.mutedInk)
      }
    }
    .frame(width: 416, alignment: .leading)
    .padding(24)
    .foregroundStyle(Color.forestInk)
    .background(Color.paperPanel)
  }
}

/// A small preview of the library, including its sidebar and paper list.
private struct AppearancePreview: View {
  let mode: AppAppearance

  var body: some View {
    thumbnail(dark: mode == .dark)
      .overlay {
        if mode == .system {
          thumbnail(dark: true).mask {
            Rectangle().frame(width: 60).frame(maxWidth: .infinity, alignment: .trailing)
          }
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 6))
      .overlay {
        RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.28))
      }
      .accessibilityHidden(true)
  }

  private func thumbnail(dark: Bool) -> some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        Image(systemName: "tree.fill").font(.system(size: 11))
        ForEach(0..<3) { _ in Capsule().frame(width: 21, height: 3).opacity(0.45) }
      }
      .frame(width: 36, height: 76)
      .background(Color.sage)
      VStack(alignment: .leading, spacing: 7) {
        HStack {
          Capsule().frame(width: 32, height: 5).foregroundStyle(Color.forestInk)
          Spacer()
          RoundedRectangle(cornerRadius: 2).frame(width: 15, height: 8)
        }
        ForEach(0..<3) { row in
          HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1).frame(width: 6, height: 8)
            Capsule().frame(width: row == 1 ? 38 : 51, height: 3)
              .foregroundStyle(Color.mutedInk.opacity(0.58))
          }
        }
      }.padding(.horizontal, 9).frame(width: 84, height: 76).background(Color.parchment)
    }
    .foregroundStyle(Color.pine)
    .environment(\.colorScheme, dark ? .dark : .light)
  }
}
