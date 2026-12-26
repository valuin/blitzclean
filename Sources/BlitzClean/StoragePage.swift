import SwiftUI

/// Storage: what fills each drive, the folders on it, and what can be cleaned up.
struct StoragePage: View {
  @ObservedObject var cleanup: QuickCleanModel
  @ObservedObject var storage: StorageBreakdownModel
  @ObservedObject var navigation: CleanNavigation
  @ObservedObject var docker: DockerStorageModel
  @ObservedObject var folders: FolderExplorerModel
  let monitor: SystemMonitor
  let worktrees: WorktreeSources
  @AppStorage("storage.showsLargestFiles") private var showsLargestFiles = false
  @ObservedObject private var inventory = ConnectedDrivesModel.shared
  @State private var inspected: StorageDrive?
  private var drives: [StorageDrive] { inventory.drives }

  var body: some View {
    Group {
      switch navigation.storagePage {
      case .drive: usage
      case .browse:
        VStack(spacing: 0) {
          header
          browser
        }
      case .cleanup:
        VStack(spacing: 0) {
          header
          Rectangle().fill(BlitzUI.separator).frame(height: 1)
          StorageCleanupView(
            storage: storage, caches: cleanup, docker: docker, worktrees: worktrees,
            onSearchDrives: { reviewFiles(drives.flatMap(\.scanRoots)) })
        }
      }
    }
    .task { inventory.refresh() }
    .onChange(of: navigation.driveDestination, initial: true) {
      if let destination = navigation.driveDestination {
        navigation.driveDestination = nil
        openDrive(destination)
      }
    }
  }

  private var header: some View {
    BlitzPageHeader(title: "Storage") {
      BlitzSegmentedPicker(
        title: "View", options: CleanStoragePage.allCases,
        selection: $navigation.storagePage, label: \.title
      ).fixedSize()
    }
  }

  @ViewBuilder private var usage: some View {
    if let inspected {
      VStack(spacing: 0) {
        header
        if let mounted = drives.first(where: {
          $0.path == inspected.path && $0.volumeID == inspected.volumeID
        }) {
          DriveContentsView(
            drive: mounted, history: storage.overview, back: { self.inspected = nil },
            browse: browseFolder
          ).id(mounted.volumeID ?? mounted.path)
        } else {
          VStack(spacing: 12) {
            Text(inventory.loaded ? "This drive was disconnected" : "Reading drives…")
              .font(BlitzType.callout).foregroundStyle(BlitzUI.secondaryText)
            Button("Back to all drives") { self.inspected = nil }.blitzButton(.secondary)
          }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
    } else {
      DriveUsageView(
        model: storage.drive, inventory: inventory, header: { header }, onDrive: openDrive,
        onBrowse: browseFolder, onCleanup: openCleanup)
    }
  }

  @ViewBuilder private var browser: some View {
    if !showsLargestFiles {
      HStack(spacing: 12) {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 2) {
            ForEach(drives) { drive in
              BlitzChip(
                title: drive.name,
                symbol: drive.internalDisk ? "internaldrive" : "externaldrive",
                isSelected: selectedDrive?.id == drive.id && folders.path != folders.homePath,
                action: { folders.open(drive.path) })
            }
            BlitzChip(
              title: "Home", symbol: "house", isSelected: folders.path == folders.homePath,
              action: { folders.open(folders.homePath) })
          }.blitzChipGroup()
        }.fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 8)
        Button("Largest files", systemImage: "list.number") {
          reviewFiles(selectedDrive?.scanRoots ?? [folders.path])
        }.blitzButton(.secondary).fixedSize()
          .help("Rank files by size on this drive.")
      }.padding(.horizontal, BlitzUI.pagePadding).padding(.bottom, 12)
    }
    if showsLargestFiles {
      LargeFileReviewView(
        model: storage.overview, monitor: monitor,
        onCleanup: openCleanup,
        onBrowseFolders: {
          storage.overview.cancelScan()
          if storage.overview.reviewRoots.count == 1,
            let root = storage.overview.reviewRoots.first
          {
            folders.open(root)
          } else if let drive = selectedDrive {
            folders.open(drive.path)
          }
          showsLargestFiles = false
        })
    } else {
      FolderExplorerView(
        model: folders,
        onManageSimulators: { openCleanup(.init(focus: .simulators, path: nil)) },
        onCleanup: openCleanup)
    }
  }

  private func browseFolder(_ path: String) {
    folders.open(path)
    showsLargestFiles = false
    navigation.storagePage = .browse
  }

  private var selectedDrive: StorageDrive? {
    guard navigation.storagePage == .browse else { return nil }
    if showsLargestFiles {
      let roots = storage.overview.reviewRoots
      if let match = drives.first(where: { Set($0.scanRoots) == Set(roots) }) { return match }
      guard roots.count == 1, let path = roots.first else { return nil }
      return StorageDrives.containing((path, drives))
    }
    return StorageDrives.containing((folders.path, drives))
  }

  private func openDrive(_ destination: DriveDestination) {
    inspected = nil
    switch destination.action {
    case .breakdown:
      if folders.isScanning { folders.cancelScan() }
      if storage.overview.isScanning { storage.overview.cancelScan() }
      inspected = destination.drive
      navigation.storagePage = .drive
    case .browse:
      if storage.overview.isScanning { storage.overview.cancelScan() }
      folders.open(destination.drive.path)
      showsLargestFiles = false
      navigation.storagePage = .browse
    case .largestFiles:
      reviewFiles(destination.drive.scanRoots)
    }
  }

  private func reviewFiles(_ roots: [String]) {
    guard !roots.isEmpty else { return }
    storage.overview.selectReviewRoots(roots)
    guard Set(storage.overview.reviewRoots) == Set(roots) else { return }
    folders.cancelScan()
    showsLargestFiles = true
    navigation.storagePage = .browse
  }

  private func openCleanup(_ route: StorageCleanupRoute) {
    if let root = route.projectRoot, root != storage.projectRoot {
      storage.selectProjectRoot(root)
    }
    storage.cleanupFocus = route.focus
    navigation.storagePage = .cleanup
  }
}
