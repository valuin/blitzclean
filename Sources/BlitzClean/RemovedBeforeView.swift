import AppKit
import SwiftUI

struct RemovedBeforeView: View {
  @ObservedObject var model: RepeatCleanupModel
  @Binding var pending: [RemovedEntry]
  @State private var showsAll = false

  private static let rowLimit = 40

  private func detail(_ summary: RepeatCleanupModel.Summary) -> String {
    if model.entries.isEmpty {
      return "Folders you delete appear here when an app or build creates them again."
    }
    if model.isChecking && model.statuses.isEmpty { return "Checking what grew back" }
    if model.entries.contains(where: {
      model.statuses[$0.id] == nil
        || (model.statuses[$0.id]?.bytes == nil && model.statuses[$0.id]?.blocker != nil)
    }) {
      return "\(summary.regrown.count) grew back. Some folders are not checked yet."
    }
    return summary.regrown.isEmpty
      ? "None of the \(model.entries.count) folders you deleted grew back."
      : "\(summary.regrown.count) folders you deleted were created again. Builds and installs can recreate them any time."
  }

  var body: some View {
    let summary = model.summary
    let rows = showsAll ? summary.ordered : Array(summary.regrown.prefix(Self.rowLimit))
    BlitzStorageSection(
      title: "Regrown folders", detail: detail(summary),
      showsContent: !model.entries.isEmpty || model.message != nil
    ) {
      VStack(spacing: 0) {
        if let message = model.message {
          BlitzStatusLine(text: message, tone: .working).padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        if summary.ready.count > 1 {
          Button(
            "Delete all \(summary.ready.count) (\(ByteText.compact(summary.ready.reduce(0) { $0 + (model.statuses[$1.id]?.bytes ?? 0) })))…"
          ) { pending = summary.ready }
          .blitzButton(.accent).disabled(!model.removing.isEmpty)
          .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12)
          .padding(.bottom, 12)
        }
        ForEach(rows) { entry in
          row(entry)
        }
        if showsAll || summary.ordered.count > rows.count {
          BlitzShowAllButton(total: summary.ordered.count, noun: "folders", isExpanded: $showsAll)
            .padding(.vertical, 8)
        }
      }
    }
  }

  private func row(_ entry: RemovedEntry) -> some View {
    let status = model.statuses[entry.id]
    let back = model.isBack(entry)
    let removing = model.removing.contains(entry.id)
    let problem = model.failures[entry.id] ?? status?.blocker
    return HStack(spacing: 12) {
      Image(systemName: symbol(entry.target.recipe)).font(.system(size: 14))
        .foregroundStyle(BlitzUI.secondaryText).frame(width: 28)
      VStack(alignment: .leading, spacing: 2) {
        Text(entry.target.title).font(BlitzType.callout).lineLimit(1)
        Text(location(entry)).font(BlitzType.caption).foregroundStyle(BlitzUI.secondaryText)
          .lineLimit(1).truncationMode(.middle).help(entry.target.path)
        Text(problem ?? history(entry)).font(BlitzType.caption)
          .foregroundStyle(problem == nil ? BlitzUI.tertiaryText : BlitzUI.warning).lineLimit(2)
      }.frame(maxWidth: .infinity, alignment: .leading)
      Group {
        if let bytes = status?.bytes, back {
          Text(ByteText.full(bytes)).font(BlitzType.callout).monospacedDigit()
            .foregroundStyle(BlitzUI.secondaryText)
        } else if status == nil {
          Text(model.isChecking ? "Checking…" : "Not checked")
            .font(BlitzType.caption).foregroundStyle(BlitzUI.tertiaryText)
        } else if status?.blocker != nil {
          Text("Not measured").font(BlitzType.caption).foregroundStyle(BlitzUI.warning)
        } else {
          BlitzStatusBadge(title: "Not back", tone: .muted)
        }
      }.frame(width: 96, alignment: .trailing)
      Group {
        if removing {
          ProgressView().controlSize(.small)
        } else if back {
          Button(entry.target.recipe == .pnpmPrune ? "Prune…" : "Delete…") {
            pending = [entry]
          }.blitzButton(.secondary).controlSize(.small).disabled(status?.blocker != nil)
        }
      }.frame(width: 124, alignment: .trailing)
      BlitzActionMenu(label: "More actions for \(entry.target.title)") {
        Button("Show in Finder") { reveal(entry.target.path) }
        Button("Copy path") {
          Pasteboard.copy(entry.target.path)
        }
      }
    }.blitzRow()
  }

  private func location(_ entry: RemovedEntry) -> String {
    HomePath.short(entry.target.path)
  }

  private func history(_ entry: RemovedEntry) -> String {
    let times = entry.removals == 1 ? "Deleted once" : "Deleted \(entry.removals) times"
    let last = entry.lastRemovedAt.formatted(.dateTime.month(.abbreviated).day())
    let freed = entry.freedBytes > 0 ? ", freeing \(ByteText.full(entry.freedBytes))" : ""
    return "\(times), last on \(last)\(freed)"
  }

  private func symbol(_ recipe: RegrowRecipe) -> String {
    switch recipe {
    case .folder: "hammer"
    case .dependencies: "shippingbox"
    case .pnpmPrune: "archivebox"
    }
  }

  private func reveal(_ path: String) {
    Finder.reveal(
      FileManager.default.fileExists(atPath: path)
        ? path : URL(fileURLWithPath: path).deletingLastPathComponent().path)
  }
}

extension [RemovedEntry] {
  @MainActor func confirmation(_ model: RepeatCleanupModel) -> (title: String, message: String) {
    let dependencies = contains { $0.target.recipe == .dependencies }
    let prune = contains { $0.target.recipe == .pnpmPrune }
    let title =
      count == 1
      ? (first?.target.recipe == .pnpmPrune
        ? "Prune the pnpm store?" : "Delete \(first?.target.title ?? "folder") again?")
      : "Delete \(count) folders again?"
    let rows = map { entry in
      let size = model.statuses[entry.id]?.bytes.map(ByteText.full) ?? "Not measured"
      let value = entry.target.recipe == .pnpmPrune ? size + " in store" : size
      return "\(entry.target.path): \(value)"
    }
    var notes = ["Each folder is checked again for running builds before it is deleted."]
    if dependencies {
      notes.append("Deleted dependencies must be reinstalled before the next run.")
    }
    if prune { notes.append("pnpm removes only unused packages from its store.") }
    return (title, rows.joined(separator: "\n") + "\n\n" + notes.joined(separator: " "))

  }
}

struct RemovalLogView: View {
  @ObservedObject var history: CleanupOverviewModel
  @State private var showsAll = false

  private static let rowLimit = 12

  var body: some View {
    let wins = history.ledger.wins
    let rows = showsAll ? wins : Array(wins.prefix(Self.rowLimit))
    BlitzStorageSection(
      title: "Removal log",
      detail: wins.isEmpty
        ? "Nothing deleted yet"
        : "\(ByteText.full(history.ledger.internalGains)) freed on this Mac so far",
      showsContent: true
    ) {
      VStack(spacing: 0) {
        ForEach(rows) { win in
          HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
              Text(win.title).font(BlitzType.callout).lineLimit(1)
              Text(win.paths.count == 1 ? HomePath.short(win.paths[0]) : "\(win.paths.count) items")
                .font(BlitzType.caption).foregroundStyle(BlitzUI.secondaryText)
                .lineLimit(1).truncationMode(.middle).help(win.paths.joined(separator: "\n"))
                .textSelection(.enabled)
            }.frame(maxWidth: .infinity, alignment: .leading)
            BlitzTrailingValue(
              value: (win.bytes ?? win.measuredGain).map(ByteText.full) ?? "—",
              detail: win.date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
            ).frame(width: 120, alignment: .trailing)
          }.blitzRow()
        }
        if wins.count > Self.rowLimit {
          BlitzShowAllButton(total: wins.count, noun: "removals", isExpanded: $showsAll)
            .padding(.vertical, 8)
        }
        if let error = history.historyError {
          BlitzStatusLine(text: error, tone: .warning).padding(12)
        }
      }
    }
  }
}
