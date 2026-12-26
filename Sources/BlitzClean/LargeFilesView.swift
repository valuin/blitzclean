import SwiftUI

/// Large videos, images, archives and folders in the user's own folders, each one click from the Trash.
struct LargeFilesView: View {
  @ObservedObject var model: LargeFilesModel
  @ObservedObject var history: CleanupOverviewModel
  let onSearchDrives: () -> Void
  @State private var showsAll = false
  private static let limit = 40

  var body: some View {
    let items = model.visibleItems
    BlitzStorageSection(
      title: "Large files", detail: detail, showsContent: true
    ) {
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 12) {
          BlitzSegmentedPicker(
            title: "File type",
            options: LargeFileKind.allCases.filter { $0 == .all || model.count($0) > 0 },
            selection: $model.filter, label: { "\($0.rawValue) \(model.count($0))" }
          ).frame(maxWidth: 520)
          Spacer(minLength: 8)
          if model.isScanning { ProgressView().controlSize(.small) }
          Button("Search every drive", action: onSearchDrives).blitzButton(.quiet)
            .controlSize(.small).fixedSize()
            .help("List the largest files on all drives")
        }
        if let message = model.message {
          HStack(spacing: 8) {
            BlitzStatusLine(text: message, tone: .working)
            if model.canUndo {
              Button("Undo") { model.undo() }.blitzButton(.secondary).controlSize(.small)
            }
          }
        }
      }.padding(.horizontal, 12).padding(.bottom, 12)
      if !items.isEmpty {
        let visible = showsAll ? items : Array(items.prefix(Self.limit))
        LazyVStack(spacing: 0) {
          ForEach(visible) { item in
            row(item)
          }
        }
        if items.count > Self.limit {
          BlitzShowAllButton(total: items.count, noun: "items", isExpanded: $showsAll)
            .padding(.horizontal, 12).padding(.bottom, 12)
        }
      }
    }
    .task { model.scanIfNeeded() }
  }

  private var detail: String {
    if model.scannedAt == nil { return "Measuring your folders" }
    let partial = model.limited ? " Some folders could not be fully read." : ""
    if model.items.isEmpty { return "No large files in your own folders.\(partial)" }
    return
      "Files over 50 MB and folders over 300 MB in your own folders. Git projects and apps are left out.\(partial)"
  }

  private func row(_ item: LargeFileItem) -> some View {
    HStack(spacing: 12) {
      ApplicationIcon(
        source: .file(item.path), size: 24, fallback: item.kind == .folders ? "folder" : "doc")
      VStack(alignment: .leading, spacing: 2) {
        Text(item.name).font(BlitzType.callout).lineLimit(1).truncationMode(.middle)
        Text(caption(item)).font(BlitzType.caption).foregroundStyle(BlitzUI.secondaryText)
          .lineLimit(1).truncationMode(.middle)
      }
      Spacer(minLength: 12)
      Text(ByteText.full(item.bytes)).font(BlitzType.callout).monospacedDigit()
        .foregroundStyle(BlitzUI.secondaryText)
      Group {
        if model.moving.contains(item.path) {
          ProgressView().controlSize(.small)
        } else {
          Button("Move to Trash") { model.trash(item, history: history) }
            .blitzButton(.secondary).controlSize(.small)
            .help("Checks the item is unchanged and not open, then moves it to the Trash")
        }
      }.frame(width: 112, alignment: .trailing)
      BlitzActionMenu(label: "More actions for \(item.name)") {
        Button("Show in Finder") { Finder.reveal(item.path) }
        Button("Copy path") { Pasteboard.copy(item.path) }
      }
    }.blitzRow()
  }

  private func caption(_ item: LargeFileItem) -> String {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let parent = URL(fileURLWithPath: item.path).deletingLastPathComponent().path
    let location = parent.hasPrefix(home) ? "~" + parent.dropFirst(home.count) : parent
    let kind =
      item.kind == .folders
      ? "Folder"
      : item.kind == .other
        ? "File"
        : String(
          item.kind.rawValue.dropLast())
    let date =
      item.modifiedAt == .distantPast
      ? "" : ", changed \(item.modifiedAt.formatted(.dateTime.month(.abbreviated).day().year()))"
    return "\(kind) in \(location)\(date)"
  }
}
