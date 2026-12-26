import SwiftUI

struct QuickCleanView: View {
  @ObservedObject var model: QuickCleanModel
  @ObservedObject var history: CleanupOverviewModel
  @State private var review: [CacheCandidate] = []
  @State private var showsNotes = false
  /// Caches start checked; reports wait for a choice, because nothing rebuilds them.
  @State private var checked: Set<String> = []

  private var isLocked: Bool { model.isBusy || !review.isEmpty }

  var body: some View {
    let items = model.candidates.filter { checked.contains($0.path) }
    BlitzStorageSection(
      title: "Caches and reports", detail: detail, showsContent: model.scannedAt != nil
    ) {
      VStack(alignment: .leading, spacing: 0) {
        if let status = model.status {
          BlitzStatusLine(text: status, tone: .working).padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
        if !model.candidates.isEmpty {
          HStack(spacing: 10) {
            Button(
              items.isEmpty
                ? "Delete…"
                : "Delete \(items.count) (\(ByteText.compact(items.reduce(0) { $0 + $1.tree.bytes })))…"
            ) { review = items }
            .blitzButton(.accent).disabled(isLocked || items.isEmpty)
            Button(items.count == model.candidates.count ? "Select none" : "Select all") {
              checked =
                items.count == model.candidates.count ? [] : Set(model.candidates.map(\.path))
            }.blitzButton(.quiet).disabled(isLocked)
          }.padding(.horizontal, 12).padding(.bottom, 8)
          if !review.isEmpty { confirmation }
          LazyVStack(spacing: 0) { ForEach(model.candidates) { row($0) } }
        }
        if !model.notes.isEmpty {
          DisclosureGroup("Kept or skipped (\(model.notes.count))", isExpanded: $showsNotes) {
            ForEach(Array(model.notes.enumerated()), id: \.offset) { note in
              Text(note.element).frame(maxWidth: .infinity, alignment: .leading)
            }
          }.font(BlitzType.body).foregroundStyle(BlitzUI.secondaryText).padding(12)
        }
      }
    }
    .onChange(of: model.candidates.map(\.path), initial: true) {
      checked = Set(model.quickCandidates.map(\.path))
    }
    .onChange(of: model.isBusy) { if model.isBusy { review = [] } }
  }

  private var detail: String {
    if model.scannedAt == nil || (model.isScanning && model.candidates.isEmpty) {
      return "Checking cache folders and reports"
    }
    if model.candidates.isEmpty {
      return "Nothing to delete. Caches appear after 7 unused days, crash reports after 30."
    }
    return
      "Caches unused for 7 days and crash reports older than 30 days. Apps rebuild their caches."
  }

  private var confirmation: some View {
    let bytes = review.reduce(0) { $0 + $1.tree.bytes }
    let includesReports = review.contains { $0.rule.kind == .diagnosticReport }
    return BlitzConfirmation(
      title: "Delete \(ByteText.compact(bytes))?",
      message: review.map {
        "\($0.rule.title) / \($0.displayName) · \(ByteText.full($0.tree.bytes))"
      }
      .joined(separator: "\n") + "\n\n"
        + (includesReports
          ? "Reports are deleted permanently. Apps can rebuild their caches."
          : "Apps can rebuild these caches. Downloads and builds may take longer next time."),
      confirmTitle: "Delete \(review.count) \(review.count == 1 ? "item" : "items")",
      onConfirm: {
        model.cleanReviewed(.init(items: review, history: history))
        review = []
      }, onCancel: { review = [] })
  }

  private func row(_ item: CacheCandidate) -> some View {
    HStack(spacing: 12) {
      Toggle(
        "Select \(item.displayName)",
        isOn: Binding(
          get: { checked.contains(item.path) },
          set: { if $0 { checked.insert(item.path) } else { checked.remove(item.path) } })
      ).toggleStyle(BlitzCheckboxStyle(showsLabel: false)).disabled(isLocked)
      ApplicationIcon(source: .file(item.path), size: 24, fallback: "folder")
      VStack(alignment: .leading, spacing: 2) {
        Text(item.displayName).font(BlitzType.callout).lineLimit(1).truncationMode(.middle)
        Text(item.rule.title).font(BlitzType.caption).foregroundStyle(BlitzUI.secondaryText)
      }.frame(maxWidth: .infinity, alignment: .leading).help(item.rule.recipe + "\n" + item.path)
      Text(ByteText.full(item.tree.bytes)).font(BlitzType.callout).monospacedDigit()
        .foregroundStyle(BlitzUI.secondaryText)
      BlitzActionMenu(label: "More actions for \(item.displayName)") {
        Button("Show in Finder") { Finder.reveal(item.path) }
      }
    }.blitzRow()
  }
}
