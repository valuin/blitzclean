import SwiftUI

struct DeveloperCleanupView: View {
  @ObservedObject var model: StorageBreakdownModel
  @State private var ageThreshold = 0
  @State private var dependencyLimit = 20
  @State private var dependencySort = DependencySort.largest
  @State private var dependencyVisibility = DependencyVisibility.canDelete
  @State private var dependencySearch = ""

  /// Every derived list for one render; the filters and sorts run once.
  private struct Listing {
    let all: [StorageItem]
    let matches: [StorageItem]
    let displayed: [StorageItem]
    let generated: [StorageItem]
    let simulatorCache: StorageItem?
    let deletableCount: Int
    let inUseCount: Int
  }

  private var listing: Listing {
    var all: [StorageItem] = []
    var generated: [StorageItem] = []
    var simulatorCache: StorageItem?
    for category in model.categories {
      for item in category.items {
        switch item.cleanupKind {
        case .nodeModules where category.id == "node-modules": all.append(item)
        case .generatedBuildCache where category.id == "node-modules": generated.append(item)
        case .simulatorCache where simulatorCache == nil && item.bytes > 0: simulatorCache = item
        default: break
        }
      }
    }
    let cutoff = Calendar.current.date(byAdding: .day, value: -ageThreshold, to: .now) ?? .now
    let filtered = all.filter { item in
      let matchesVisibility: Bool
      switch dependencyVisibility {
      case .canDelete: matchesVisibility = item.cleanupAvailability?.isReady == true
      case .inUse: matchesVisibility = item.activeProcesses?.isEmpty == false
      case .all: matchesVisibility = true
      }
      let matchesAge = ageThreshold == 0 || (item.lastActivityAt ?? .distantFuture) < cutoff
      let matchesSearch =
        dependencySearch.isEmpty
        || item.name.localizedCaseInsensitiveContains(dependencySearch)
        || item.path.localizedCaseInsensitiveContains(dependencySearch)
      return matchesVisibility && matchesAge && matchesSearch
    }
    let matches =
      switch dependencySort {
      case .largest: filtered.sorted { $0.bytes > $1.bytes }
      case .oldest:
        filtered.sorted {
          ($0.lastActivityAt ?? .distantFuture) < ($1.lastActivityAt ?? .distantFuture)
        }
      }
    return Listing(
      all: all, matches: matches, displayed: Array(matches.prefix(dependencyLimit)),
      generated: generated.sorted { $0.bytes > $1.bytes }, simulatorCache: simulatorCache,
      deletableCount: all.count(where: { $0.cleanupAvailability?.isReady == true }),
      inUseCount: all.count(where: { $0.activeProcesses?.isEmpty == false }))
  }

  var body: some View {
    let listing = listing
    VStack(spacing: 28) {
      BlitzStorageSection(
        title: "Dependencies",
        detail: dependencyDetail(listing),
        showsContent: !listing.all.isEmpty
      ) {
        nodeControls(listing)
        if listing.matches.isEmpty {
          BlitzEmptyRow(
            text: model.isScanning
              ? "Scanning dependency folders…" : "No dependency folders match these filters",
            isLoading: model.isScanning)
        } else {
          LazyVStack(spacing: 0) {
            ForEach(listing.displayed) { item in itemRow(item) }
          }
        }
        if listing.matches.count > dependencyLimit {
          Button("Show next \(min(20, listing.matches.count - dependencyLimit)) folders") {
            dependencyLimit += 20
          }.blitzButton(.quiet).controlSize(.small)
            .frame(maxWidth: .infinity, alignment: .leading).padding(12)
        }
      }
      .onChange(of: dependencySearch) { _, _ in dependencyLimit = 20 }
      .onChange(of: dependencySort) { _, _ in dependencyLimit = 20 }
      .onChange(of: dependencyVisibility) { _, _ in dependencyLimit = 20 }
      .onChange(of: ageThreshold) { _, _ in dependencyLimit = 20 }

      if !listing.generated.isEmpty {
        BlitzStorageSection(
          title: "Build output",
          detail:
            "\(ByteText.full(listing.generated.reduce(0) { $0 + $1.bytes })) from npm, Vercel and Trigger. The next build creates it again.",
          showsContent: true
        ) {
          ForEach(listing.generated) { item in itemRow(item) }
        }
      }

      if let simulatorCache = listing.simulatorCache {
        BlitzStorageSection(
          title: "Simulator cache", detail: "Temporary simulator data, created again when needed.",
          showsContent: true
        ) {
          itemRow(simulatorCache)
        }
      }
    }
  }

  private func dependencyDetail(_ listing: Listing) -> String {
    if !listing.all.isEmpty {
      return
        "\(ByteText.full(listing.all.reduce(0) { $0 + $1.bytes })) in \(listing.all.count) projects. Your package manager installs them again."
    }
    return model.isScanning ? "Looking through your projects" : "No dependency folders found"
  }

  private func itemRow(_ item: StorageItem) -> some View {
    CleanupItemRow(
      item: item,
      isSelected: model.selectedPaths.contains(item.path),
      onSelectionChange: { model.setSelected($0) },
      onStopAndSelect: { model.stopProcessesAndSelect($0) },
      isStoppingProcesses: model.stoppingProcessPath == item.path)
  }

  private func nodeControls(_ listing: Listing) -> some View {
    let selectable = listing.displayed.filter { $0.cleanupAvailability?.isReady == true }
    return VStack(spacing: 9) {
      HStack(spacing: 10) {
        BlitzSegmentedPicker(
          title: "Status", options: [DependencyVisibility.canDelete, .inUse, .all],
          selection: $dependencyVisibility,
          label: { value in
            switch value {
            case .canDelete: "Can delete \(listing.deletableCount)"
            case .inUse: "In use \(listing.inUseCount)"
            case .all: "All \(listing.all.count)"
            }
          }
        ).frame(width: 330)
        BlitzSearchField(title: "Find a project or path", text: $dependencySearch)
          .frame(minWidth: 180)
      }
      HStack(alignment: .top, spacing: 12) {
        BlitzSegmentedPicker(
          title: "Age", options: [0, 7, 30, 90], selection: $ageThreshold,
          label: { $0 == 0 ? "Any age" : "\($0)+ days" })
        BlitzSegmentedPicker(
          title: "Sort", options: DependencySort.allCases, selection: $dependencySort,
          label: { $0.rawValue }
        ).frame(width: 200)
      }
      HStack {
        Text(
          "\(listing.matches.count) \(listing.matches.count == 1 ? "folder" : "folders"), "
            + ByteText.full(listing.matches.reduce(0) { $0 + $1.bytes })
        )
        .font(BlitzType.caption).monospacedDigit().foregroundStyle(BlitzUI.secondaryText)
        Spacer()
        Button("Select visible") {
          for item in selectable {
            model.setSelected(StorageSelection(path: item.path, isSelected: true))
          }
        }.blitzButton(.quiet).controlSize(.small).disabled(selectable.isEmpty)
        Button("Clear selection") { model.clearSelection() }
          .blitzButton(.quiet).controlSize(.small).disabled(model.selectedPaths.isEmpty)
      }
    }
    .padding(.horizontal, 12).padding(.bottom, 8)
  }
}

struct DeveloperCleanupActions: View {
  @ObservedObject var model: StorageBreakdownModel
  @State private var showsConfirmation = false

  var body: some View {
    let selected = model.selectedItems
    let bytes = selected.reduce(0) { $0 + $1.bytes }
    VStack(spacing: 0) {
      if !selected.isEmpty || model.isCleaning || model.cleanupMessage != nil {
        StorageActionBar(
          summary: "\(selected.count) selected, \(ByteText.full(bytes))",
          progress: model.isCleaning
            ? "Deleting \(model.cleanupCompletedCount) of \(model.cleanupTotalCount)" : nil,
          message: model.cleanupMessage, actionTitle: "Delete…",
          emphasis: .accent, isDisabled: selected.isEmpty || model.isCleaning,
          action: { showsConfirmation = true }
        ).padding(.horizontal, BlitzUI.pagePadding).background(BlitzUI.canvasBackground)
      }
      if showsConfirmation {
        BlitzConfirmation(
          title: "Delete \(ByteText.full(bytes))?",
          message:
            selected.map { "\($0.path) · \(ByteText.full($0.bytes))" }.joined(separator: "\n")
            + "\n\nThis cannot be undone. Each folder is checked again first; folders in use or changed are kept.",
          confirmTitle: "Delete \(selected.count) \(selected.count == 1 ? "folder" : "folders")",
          onConfirm: {
            showsConfirmation = false
            model.cleanSelected()
          }, onCancel: { showsConfirmation = false })
      }
    }
  }
}

private struct CleanupItemRow: View {
  let item: StorageItem
  let isSelected: Bool
  let onSelectionChange: (StorageSelection) -> Void
  let onStopAndSelect: (StorageItem) -> Void
  let isStoppingProcesses: Bool
  @State private var showsProcesses = false

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Toggle(
          "Select \(item.name)",
          isOn: Binding(
            get: { isSelected },
            set: { value in
              onSelectionChange(StorageSelection(path: item.path, isSelected: value))
            }
          )
        )
        .toggleStyle(BlitzCheckboxStyle(showsLabel: false))
        .disabled(!isReady)

        ApplicationIcon(source: .storage(item.path), size: 26, fallback: "shippingbox")
        VStack(alignment: .leading, spacing: 3) {
          Text(item.name).font(BlitzType.callout).lineLimit(1)
          Text(HomePath.short(item.path)).font(BlitzType.caption).foregroundStyle(
            BlitzUI.secondaryText
          )
          .lineLimit(1).truncationMode(.middle).help(item.path)
        }.frame(maxWidth: .infinity, alignment: .leading)

        Text(
          item.lastActivityAt.map { "Changed \($0.formatted(.relative(presentation: .named)))" }
            ?? ""
        ).font(BlitzType.caption).foregroundStyle(BlitzUI.secondaryText).lineLimit(1)
          .frame(width: 140, alignment: .trailing)
          .help(
            item.lastActivityAt?.formatted(date: .abbreviated, time: .shortened)
              ?? "Project activity could not be fully checked")

        if let processes = item.activeProcesses, !processes.isEmpty {
          BlitzStatusBadge(title: "\(processes.count) running", tone: .warning)
        } else if case .blocked(let reason) = item.cleanupAvailability {
          StorageAvailabilityLabel(reason: reason)
        }

        Text(ByteText.full(item.bytes)).font(BlitzType.callout).monospacedDigit()
          .foregroundStyle(BlitzUI.secondaryText).frame(width: 80, alignment: .trailing)
          .help(diskUsageHelp)

        BlitzActionMenu(label: "Actions for \(item.name)") {
          Button("Show in Finder") { Finder.reveal(item.path) }
          if let processes = item.activeProcesses, !processes.isEmpty {
            Button(showsProcesses ? "Hide running processes" : "Show running processes") {
              showsProcesses.toggle()
            }
          }
        }
      }
      .blitzRow()

      if showsProcesses, let processes = item.activeProcesses, !processes.isEmpty {
        RunningProcessesDetail(
          item: item,
          processes: processes,
          isStopping: isStoppingProcesses,
          onStopAndSelect: onStopAndSelect
        )
      }
    }
  }

  private var isReady: Bool {
    item.cleanupAvailability?.isReady == true
  }

  private var diskUsageHelp: String {
    guard let contentBytes = item.contentBytes, contentBytes < item.bytes else {
      return "Space this folder consumes on the drive."
    }

    return "The drive reserves whole storage blocks for every file. "
      + "Thousands of tiny dependency files can therefore consume more disk space than their file data."
  }
}

private struct RunningProcessesDetail: View {
  let item: StorageItem
  let processes: [ProjectProcessInfo]
  let isStopping: Bool
  let onStopAndSelect: (StorageItem) -> Void
  @State private var reviewingStop = false

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack {
        Text("Processes using this project")
          .font(BlitzType.captionEmphasis)
        Spacer()

        if isStopping {
          ProgressView().controlSize(.small)
          Text("Stopping…").font(BlitzType.caption).foregroundStyle(BlitzUI.secondaryText)
        } else {
          Button("Stop them and select…") { reviewingStop = true }
            .blitzButton(.secondary).controlSize(.small)
        }
      }

      ForEach(processes) { process in
        HStack(spacing: 8) {
          Text(process.name).font(BlitzType.label)
          Text("PID \(process.processID)").monospacedDigit()
            .foregroundStyle(BlitzUI.secondaryText)
          Spacer()
          Text(process.listeningPorts.isEmpty ? "No listening ports" : portList(process))
            .monospacedDigit().foregroundStyle(BlitzUI.secondaryText)
        }
        .font(BlitzType.caption)
      }

      if reviewingStop {
        BlitzConfirmation(
          title: "Stop running processes?",
          message:
            "Unsaved work in them is lost. The folder is selected after it has been checked again.",
          confirmTitle: "Stop and select",
          onConfirm: {
            reviewingStop = false
            onStopAndSelect(item)
          }, onCancel: { reviewingStop = false })
      }
    }
    .padding(.leading, 50)
    .padding(.trailing, 14)
    .padding(.vertical, 10)
  }

  private func portList(_ process: ProjectProcessInfo) -> String {
    "Ports "
      + process.listeningPorts.map { port in
        ":\(port)"
      }.joined(separator: ", ")
  }
}

private enum DependencySort: String, CaseIterable, Identifiable {
  case largest = "Largest"
  case oldest = "Oldest"

  var id: Self {
    self
  }
}

private enum DependencyVisibility: String, CaseIterable, Identifiable {
  case canDelete
  case inUse
  case all

  var id: Self {
    self
  }
}

private struct StorageAvailabilityLabel: View {
  /// Why the folder cannot be selected.
  let reason: String

  var body: some View {
    BlitzStatusBadge(title: blockedLabel(reason), tone: .warning).help(blockedHelp(reason))
  }

  private func blockedLabel(_ reason: String) -> String {
    switch reason {
    case "Project is in use":
      return "In use"
    case "No exact reinstall lock":
      return "Lockfile missing"
    case "Missing package.json":
      return "Not a project"
    default:
      return reason
    }
  }

  private func blockedHelp(_ reason: String) -> String {
    switch reason {
    case "Project is in use":
      return
        "A running process has this project open. Stop its dev server or task, then scan again."
    case "No exact reinstall lock":
      return
        "No npm, pnpm, Yarn, or Bun lockfile was found, so an exact reinstall is not guaranteed."
    case "Missing package.json":
      return "No package.json was found for this dependency folder."
    default:
      return reason
    }
  }
}

struct DockerStorageView: View {
  @ObservedObject var model: DockerStorageModel
  @State private var showsConfirmation = false

  var body: some View {
    let reclaimable = model.snapshot?.rebuildableBytes ?? 0
    BlitzStorageSection(title: "Docker", detail: detail, showsContent: true) {
      VStack(alignment: .leading, spacing: 0) {
        if let message = model.errorMessage ?? model.cleanupMessage {
          BlitzStatusLine(text: message, tone: model.errorMessage == nil ? .working : .warning)
            .padding(.horizontal, 12).padding(.bottom, 12)
        }
        if let snapshot = model.snapshot {
          BlitzProcessButton(
            title: "Delete unused images and build cache…", label: "Delete unused Docker data",
            isBusy: model.isCleaning
          ) { showsConfirmation = true }
          .disabled(reclaimable == 0 || model.isRefreshing)
          .padding(.horizontal, 12).padding(.bottom, 8)
          if reclaimable == 0 {
            Text("Nothing unused right now.").font(BlitzType.body)
              .foregroundStyle(BlitzUI.secondaryText).padding(.horizontal, 12)
              .padding(.bottom, 8)
          }
          if showsConfirmation {
            BlitzConfirmation(
              title: "Delete unused images and build cache?",
              message:
                "This frees up to \(ByteText.full(reclaimable)). Named images, containers and database volumes stay.",
              confirmTitle: "Delete unused data",
              onConfirm: {
                showsConfirmation = false
                model.cleanRebuildable()
              }, onCancel: { showsConfirmation = false })
          }
          ForEach(snapshot.categories) { DockerCategoryRow(category: $0) }
        }
      }
    }
  }

  private var detail: String {
    if let snapshot = model.snapshot {
      return
        "\(ByteText.full(snapshot.totalBytes)) used, of which up to \(ByteText.full(snapshot.rebuildableBytes)) can go. Containers and volumes are never deleted here."
    }
    if model.isRefreshing { return "Reading images, containers and volumes" }
    return model.isInstalled ? "Docker is not running" : "Docker is not installed"
  }
}

private struct DockerCategoryRow: View {
  let category: DockerStorageCategory

  var body: some View {
    HStack(spacing: 12) {
      Text(category.name == "Build Cache" ? "Build cache" : category.name).font(BlitzType.callout)
      Text("\(category.activeCount.formatted()) of \(category.totalCount.formatted()) in use")
        .font(BlitzType.body).foregroundStyle(BlitzUI.secondaryText)
      Spacer()
      Text(ByteText.full(category.sizeBytes)).font(BlitzType.callout).monospacedDigit()
        .foregroundStyle(BlitzUI.secondaryText)
    }.blitzRow()
  }
}
