import SwiftUI

struct WorktreeSources {
  let model: DeveloperBrowserModel
  let processes: DevProcessModel
  let workspaces: WorkspaceController
}

enum CleanupCategory: String, CaseIterable, Identifiable {
  case caches, regrown, oldFiles, largeFiles, projects, worktrees, simulators, docker, log
  var id: Self { self }

  var title: String {
    switch self {
    case .caches: "Caches and reports"
    case .regrown: "Regrown folders"
    case .oldFiles: "Old downloads"
    case .largeFiles: "Large files"
    case .projects: "Project folders"
    case .worktrees: "Git worktrees"
    case .simulators: "Simulators"
    case .docker: "Docker"
    case .log: "Removal log"
    }
  }

  init(_ focus: StorageCleanupFocus) {
    self =
      switch focus {
      case .oldFiles: .oldFiles
      case .largeFiles: .largeFiles
      case .caches: .caches
      case .simulators: .simulators
      case .regrown: .regrown
      case .projects: .projects
      case .docker: .docker
      }
  }
}

/// What can be deleted, by kind on the left; the chosen kind's items on the right.
struct StorageCleanupView: View {
  @ObservedObject var storage: StorageBreakdownModel
  @ObservedObject var caches: QuickCleanModel
  @ObservedObject var docker: DockerStorageModel
  let worktrees: WorktreeSources
  let onSearchDrives: () -> Void
  @StateObject private var simulators = SimulatorDevicesModel()
  @AppStorage("storage.cleanupCategory") private var category = CleanupCategory.caches
  @State private var repeatPending: [RemovedEntry] = []
  @State private var worktreePending: PendingProcessAction?

  var body: some View {
    HStack(spacing: 0) {
      CleanupCategoryList(
        storage: storage, caches: caches, docker: docker, simulators: simulators,
        repeats: storage.repeats, oldFiles: storage.oldFiles, largeFiles: storage.largeFiles,
        worktrees: worktrees.model, history: storage.overview, category: $category
      ).frame(width: 236)
      Rectangle().fill(BlitzUI.separator).frame(width: 1)
      ScrollView {
        content.padding(.horizontal, 8).padding(.vertical, 12)
          .frame(maxWidth: .infinity, alignment: .topLeading)
      }
      .id(category)
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if category == .projects { DeveloperCleanupActions(model: storage) }
      }
    }
    .scrollIndicators(.never)
    .overlay(alignment: .bottom) { regrownConfirmation }
    .blitzConfirmation($worktreePending)
    .onChange(of: storage.cleanupFocus, initial: true) {
      guard let focus = storage.cleanupFocus else { return }
      category = CleanupCategory(focus)
      storage.cleanupFocus = nil
    }
    .onChange(of: category) {
      repeatPending = []
      worktreePending = nil
    }
    .task { await scanWhatIsMissing() }
  }

  /// Fills in the sizes beside each kind; results that are still fresh are reused.
  private func scanWhatIsMissing() async {
    if caches.scannedAt == nil { caches.scan() }
    storage.repeats.check()
    storage.oldFiles.scanIfNeeded()
    storage.largeFiles.scanIfNeeded()
    storage.scanCleanupIfNeeded()
    docker.refreshIfNeeded()
    worktrees.model.loadIfNeeded()
    if !simulators.loaded { await simulators.refresh() }
  }

  @ViewBuilder private var content: some View {
    switch category {
    case .caches: QuickCleanView(model: caches, history: storage.overview)
    case .regrown: RemovedBeforeView(model: storage.repeats, pending: $repeatPending)
    case .oldFiles: OldFilesView(model: storage.oldFiles, history: storage.overview)
    case .largeFiles:
      LargeFilesView(
        model: storage.largeFiles, history: storage.overview, onSearchDrives: onSearchDrives)
    case .projects: DeveloperCleanupView(model: storage)
    case .worktrees:
      WorktreeCleanupView(
        model: worktrees.model, processes: worktrees.processes, workspaces: worktrees.workspaces,
        history: storage.overview, pending: $worktreePending)
    case .simulators: SimulatorDevicesView(model: simulators, history: storage.overview)
    case .docker: DockerStorageView(model: docker)
    case .log: RemovalLogView(history: storage.overview)
    }
  }

  @ViewBuilder private var regrownConfirmation: some View {
    if !repeatPending.isEmpty {
      let review = repeatPending.confirmation(storage.repeats)
      BlitzConfirmation(
        title: review.title, message: review.message,
        confirmTitle: repeatPending.count == 1 ? "Delete again" : "Delete \(repeatPending.count)",
        onConfirm: {
          storage.repeats.remove(repeatPending)
          repeatPending = []
        }, onCancel: { repeatPending = [] })
    }
  }
}

private struct CleanupCategoryList: View {
  @ObservedObject var storage: StorageBreakdownModel
  @ObservedObject var caches: QuickCleanModel
  @ObservedObject var docker: DockerStorageModel
  @ObservedObject var simulators: SimulatorDevicesModel
  @ObservedObject var repeats: RepeatCleanupModel
  @ObservedObject var oldFiles: OldFilesModel
  @ObservedObject var largeFiles: LargeFilesModel
  @ObservedObject var worktrees: DeveloperBrowserModel
  @ObservedObject var history: CleanupOverviewModel
  @Binding var category: CleanupCategory

  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(spacing: 0) {
          ForEach(CleanupCategory.allCases) { row($0) }
        }.padding(8)
      }
      Button("Scan again", action: scanAll).blitzButton(.secondary)
        .disabled(isScanning || isBusy)
        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
    }
  }

  private func row(_ item: CleanupCategory) -> some View {
    Button {
      category = item
    } label: {
      HStack(spacing: 8) {
        Text(item.title).font(BlitzType.callout).foregroundStyle(BlitzUI.primaryText).lineLimit(1)
        Spacer(minLength: 4)
        if let bytes = bytes(item) {
          Text(ByteText.compact(bytes)).font(BlitzType.callout).monospacedDigit()
            .foregroundStyle(BlitzUI.secondaryText)
        } else if scanning(item) {
          ProgressView().controlSize(.mini)
        }
      }
      .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 34)
      .contentShape(Rectangle())
    }
    .buttonStyle(BlitzSelectionButtonStyle(isSelected: item == category))
    .accessibilityAddTraits(item == category ? .isSelected : [])
  }

  /// Space the kind holds; nil while unknown, and for kinds with nothing to delete.
  private func bytes(_ item: CleanupCategory) -> UInt64? {
    let bytes: UInt64? =
      switch item {
      case .caches: caches.candidates.reduce(0) { $0 + $1.tree.bytes }
      case .regrown: repeats.summary.regrownBytes
      case .oldFiles: oldFiles.totalBytes
      case .largeFiles: largeFiles.totalBytes
      case .projects: storage.categories.flatMap(\.items).reduce(0) { $0 + $1.bytes }
      case .worktrees:
        worktrees.artifacts.filter { $0.kind == .worktree }.reduce(0) { $0 + ($1.bytes ?? 0) }
      case .simulators: simulators.devices.reduce(0) { $0 + $1.bytes }
      case .docker: docker.snapshot?.rebuildableBytes
      case .log: nil
      }
    return bytes == 0 ? nil : bytes
  }

  private func scanning(_ item: CleanupCategory) -> Bool {
    switch item {
    case .caches: caches.isScanning
    case .regrown: repeats.isChecking
    case .oldFiles: oldFiles.isScanning
    case .largeFiles: largeFiles.isScanning
    case .projects: storage.isScanning
    case .worktrees: worktrees.isScanning
    case .simulators: simulators.isRefreshing
    case .docker: docker.isRefreshing
    case .log: false
    }
  }

  private var isScanning: Bool { CleanupCategory.allCases.contains(where: scanning) }

  private var isBusy: Bool {
    storage.isCleaning || caches.isCleaning || docker.isCleaning || simulators.busyID != nil
      || !repeats.removing.isEmpty || !worktrees.deleting.isEmpty || oldFiles.isTrashing
      || !largeFiles.moving.isEmpty
  }

  private func scanAll() {
    storage.scanCleanup()
    caches.scan()
    docker.refresh()
    repeats.check(force: true)
    oldFiles.scan()
    largeFiles.scan()
    worktrees.scan()
    Task { await simulators.refresh() }
  }
}

/// The heading and items of one kind of clean-up.
struct BlitzStorageSection<Content: View>: View {
  let title: String
  /// What the kind holds and what deleting it means.
  let detail: String
  /// False when there is nothing to act on; the heading alone states that.
  let showsContent: Bool
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(BlitzType.title)
        Text(detail).font(BlitzType.callout).foregroundStyle(BlitzUI.secondaryText)
          .fixedSize(horizontal: false, vertical: true)
      }.padding(.horizontal, 12).padding(.bottom, 12)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
      if showsContent { content }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
