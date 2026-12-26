import AppKit
import SwiftUI

/// One-line empty or loading state.
struct BlitzEmptyRow: View {
  let text: String
  let isLoading: Bool

  var body: some View {
    HStack(spacing: 8) {
      if isLoading { ProgressView().controlSize(.small) }
      Text(text).font(BlitzType.body).foregroundStyle(BlitzUI.secondaryText)
    }.frame(maxWidth: .infinity, minHeight: 56)
  }
}

/// Expands a capped list.
struct BlitzShowAllButton: View {
  let total: Int
  let noun: String
  @Binding var isExpanded: Bool

  var body: some View {
    Button(isExpanded ? "Show fewer" : "Show all \(total.formatted()) \(noun)") {
      isExpanded.toggle()
    }.blitzButton(.quiet).controlSize(.small)
  }
}

/// Result or error text shown beside the action that produced it.
struct BlitzStatusLine: View {
  let text: String
  let tone: BlitzStatusTone

  var body: some View {
    Text(text).font(BlitzType.body)
      .foregroundStyle(tone == .warning || tone == .critical ? tone.color : BlitzUI.supportingText)
      .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// Monospaced trailing value column, with an optional second line such as a date.
struct BlitzTrailingValue: View {
  let value: String
  let detail: String?

  var body: some View {
    VStack(alignment: .trailing, spacing: 2) {
      Text(value).font(BlitzType.numeric).foregroundStyle(BlitzUI.supportingText)
      if let detail {
        Text(detail).font(BlitzType.caption).foregroundStyle(BlitzUI.tertiaryText)
      }
    }.monospacedDigit().lineLimit(1)
  }
}

enum Pasteboard {
  @MainActor static func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
  }
}

enum Finder {
  @MainActor static func reveal(_ path: String) {
    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
  }

  @MainActor static func chooseFolder() -> String? {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = false
    return panel.runModal() == .OK ? panel.url?.path : nil
  }
}

/// Menu row with a trailing checkmark for an on/off choice; menus use buttons, not toggles.
struct MenuCheckLabel: View {
  let title: String
  let isOn: Bool

  var body: some View {
    HStack {
      Text(title)
      Spacer()
      Image(systemName: "checkmark").opacity(isOn ? 1 : 0)
    }.accessibilityValue(isOn ? "On" : "Off")
  }
}

/// Bottom bar for a selection or reclaimable total and its one cleanup action.
struct StorageActionBar: View {
  let summary: String
  /// Shown with a spinner while the action runs.
  let progress: String?
  /// Result of the last action.
  let message: String?
  let actionTitle: String
  /// Accent only for the page's main bulk action; inline section bars stay secondary.
  let emphasis: BlitzButtonEmphasis
  let isDisabled: Bool
  let action: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if let progress {
        HStack(spacing: 8) {
          ProgressView().controlSize(.small)
          Text(progress).font(BlitzType.caption).monospacedDigit()
            .foregroundStyle(BlitzUI.secondaryText)
        }
      } else if let message {
        BlitzStatusLine(text: message, tone: .working)
      }
      HStack {
        Text(summary).font(BlitzType.label).monospacedDigit()
        Spacer()
        Button(actionTitle, action: action).blitzButton(emphasis).disabled(isDisabled)
      }
    }
    .padding(.vertical, 12)
    .overlay(alignment: .top) { BlitzRowDivider(leading: 0) }
  }
}
