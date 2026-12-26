import AppKit
import SwiftUI

/// Everything that is running: apps, AI sessions and project tools, with what each one uses.
/// The first row is the Mac itself, and its details say what to fix.
struct AppsPage: View {
  struct Models {
    let monitor: SystemMonitor
    let memory: MemoryRescueModel
    let processes: DevProcessModel
    let recovery: AppRecoveryModel
    let storage: StorageBreakdownModel
    let restarts: RestartReportModel
  }

  let models: Models
  @ObservedObject var navigation: CleanNavigation
  @ObservedObject private var monitor: SystemMonitor
  @ObservedObject private var memory: MemoryRescueModel
  @ObservedObject private var processes: DevProcessModel
  @ObservedObject private var recovery: AppRecoveryModel
  @ObservedObject private var storage: StorageBreakdownModel
  @ObservedObject private var drive: DriveBreakdownModel
  @ObservedObject private var restarts: RestartReportModel
  @StateObject private var background = BackgroundLoadModel()
  @StateObject private var forceQuit = ForceQuitModel()
  @State private var mode = AppListMode.apps
  @State private var sort = AppSort.memory
  @State private var query = ""
  @State private var otherSelection = ""
  @State private var liveApps: [MemoryApp] = []
  @State private var regularIDs: Set<Int32> = []
  @State private var pending: PendingProcessAction?

  init(models: Models, navigation: CleanNavigation) {
    self.models = models
    self.navigation = navigation
    monitor = models.monitor
    memory = models.memory
    processes = models.processes
    recovery = models.recovery
    storage = models.storage
    drive = models.storage.drive
    restarts = models.restarts
  }

  private var commands: ConsumerCommands { .init(processes: processes, memory: memory) }

  var body: some View {
    Group {
      switch mode {
      case .apps: appsPage
      case .processes: processesPage
      case .background: backgroundPage
      }
    }
    .blitzConfirmation($pending)
    .task {
      memory.refresh()
      processes.refresh()
      drive.scanIfNeeded()
      scan(force: false)
    }
    .onChange(of: recovery.isScanning) { if recovery.isScanning { refreshLiveApps() } }
    .onChange(of: memory.scannedAt) { refreshLiveApps() }
    .onReceive(Self.workspace(NSWorkspace.didLaunchApplicationNotification)) { _ in
      scan(force: false)
    }
    .onReceive(Self.workspace(NSWorkspace.didTerminateApplicationNotification)) { _ in
      scan(force: false)
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in scan(force: true) }
  }

  private static func workspace(_ name: Notification.Name) -> NotificationCenter.Publisher {
    NSWorkspace.shared.notificationCenter.publisher(for: name)
  }

  private var header: some View {
    BlitzPageHeader(title: "Apps") {
      BlitzSegmentedPicker(
        title: "What to list", options: AppListMode.allCases, selection: $mode,
        label: { $0.rawValue }
      ).fixedSize()
      BlitzSearchField(title: "Search", text: $query).frame(minWidth: 90, maxWidth: 170)
    }
  }

  // MARK: Apps

  @ViewBuilder private var appsPage: some View {
    let apps = apps
    let rows = AppsListing.rows(
      .init(
        consumers: processes.consumers, threads: processes.threadsByID,
        activity: processes.activity, lowPriority: processes.backgrounded, apps: apps,
        crashes: recovery.crashes, system: monitor.topCPUProcesses.filter { $0.id != getpid() },
        query: query, sort: sort, now: .now))
    let frozen = apps.filter(\.health.isFrozen).map(\.app)
    let problems = MacProblems.make(problemInput(frozen: frozen.count))
    let selected = rows.first { $0.id == navigation.selectedApp }
    let selectedID = selected?.id ?? AppsListing.macID
    BlitzListDetail {
      VStack(spacing: 0) {
        header
        columnTitles
        ScrollView {
          LazyVStack(spacing: 0) {
            if query.isEmpty {
              macRow(
                problems.filter { $0.urgency > 0 }.count,
                isSelected: selectedID == AppsListing.macID
              )
              .id(AppsListing.macID)
            }
            ForEach(rows) { row in
              appRow(row, isSelected: row.id == selectedID)
            }
            if rows.isEmpty {
              BlitzEmptyRow(
                text: processes.scannedAt == nil ? "Reading what is running…" : "No matches",
                isLoading: processes.scannedAt == nil)
            }
          }.padding(.horizontal, 8).padding(.bottom, 12)
        }
        .blitzArrowKeys(
          (query.isEmpty ? [AppsListing.macID] : []) + rows.map(\.id), selected: selectedID
        ) { navigation.selectedApp = $0 }
      }
    } detail: {
      if let selected {
        AppDetail(
          row: selected, commands: commands,
          thread: thread(selected), recovery: recovery, forceQuit: forceQuit,
          message: message, onConfirm: { pending = $0 }, onUnfreeze: unfreeze,
          onForceQuit: runForceQuit
        ).id(selected.id)
      } else {
        MacDetail(
          problems: problems, message: message, monitor: monitor, memory: memory,
          processes: processes, drive: drive, perform: { perform($0, frozen: frozen) })
      }
    }
  }

  private func thread(_ row: AppRow) -> AIThread? {
    guard case .consumer(let consumer) = row.content else { return nil }
    return consumer.threadID.flatMap { processes.threadsByID[$0] }
  }

  private var message: String? {
    recovery.status ?? drive.message?.text ?? processes.consumerMessage ?? processes.threadMessage
  }

  private var columnTitles: some View {
    HStack(spacing: 10) {
      sortButton("Name", .name).frame(maxWidth: .infinity, alignment: .leading)
      sortButton("CPU", .cpu).frame(width: AppColumns.cpu, alignment: .trailing)
      sortButton("Memory", .memory).frame(width: AppColumns.memory, alignment: .trailing)
    }.padding(.horizontal, 20).frame(height: 28)
  }

  private func sortButton(_ title: String, _ value: AppSort) -> some View {
    Button {
      sort = value
    } label: {
      HStack(spacing: 4) {
        if sort == value, value != .name { sortMark(value) }
        Text(title)
        if sort == value, value == .name { sortMark(value) }
      }.font(BlitzType.body)
        .foregroundStyle(sort == value ? BlitzUI.primaryText : BlitzUI.secondaryText)
        .contentShape(Rectangle())
    }.buttonStyle(.plain).blitzPointingHand().accessibilityLabel("Sort by \(title)")
      .accessibilityAddTraits(sort == value ? .isSelected : [])
  }

  private func sortMark(_ value: AppSort) -> some View {
    Image(systemName: value == .name ? "chevron.up" : "chevron.down")
      .font(.system(size: 8, weight: .semibold))
  }

  private func macRow(_ count: Int, isSelected: Bool) -> some View {
    BlitzListRow(title: "This Mac", isSelected: isSelected) {
      navigation.selectedApp = nil
    } leading: {
      MacIcon(size: 24)
    } trailing: {
      if count > 0 {
        BlitzColumn(text: "\(count) to fix", width: AppColumns.state, tone: .warning)
      }
      BlitzColumn(
        text: monitor.snapshot.cpuUsage.map(PercentText.make) ?? "", width: AppColumns.cpu)
      BlitzColumn(text: ByteText.full(monitor.snapshot.ramUsed), width: AppColumns.memory)
    }
  }

  private func appRow(_ row: AppRow, isSelected: Bool) -> some View {
    BlitzListRow(title: row.name, isSelected: isSelected) {
      navigation.selectedApp = row.id
    } leading: {
      AppRowIcon(row: row, size: 24)
    } trailing: {
      if let state = row.state {
        BlitzColumn(text: state.title, width: AppColumns.state, tone: state.tone)
      }
      BlitzColumn(text: row.cpu.map(CPUText.whole) ?? "", width: AppColumns.cpu)
      BlitzColumn(text: row.memory.map(ByteText.full) ?? "", width: AppColumns.memory)
    }
  }

  /// Every app is checked, but only Dock apps are listed, plus any other app while it is frozen.
  private var apps: [(app: MemoryApp, health: AppHealth)] {
    liveApps.compactMap { app in
      let result = recovery.result(for: app)
      let health = AppHealth(
        outcome: result?.outcome, health: recovery.check(for: app)?.health, detail: result?.detail)
      return RecoveryAppRoster.isListed(
        .init(isRegular: regularIDs.contains(app.processID), needsAttention: health.isFrozen))
        ? (app, health) : nil
    }
  }

  // MARK: Processes

  @ViewBuilder private var processesPage: some View {
    let ranked = MemoryProcessRanking.ranked(
      .init(processes: processes.resources, query: query, sort: sort))
    let selected = ranked.first { "\($0.processID)" == otherSelection } ?? ranked.first
    BlitzListDetail {
      VStack(spacing: 0) {
        header
        columnTitles
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(ranked) { process in
              BlitzListRow(title: process.name, isSelected: process.id == selected?.id) {
                otherSelection = "\(process.processID)"
              } leading: {
                ApplicationIcon(
                  source: .process(process.processID), size: 24, fallback: "terminal")
              } trailing: {
                BlitzColumn(text: CPUText.whole(process.cpuPercent), width: AppColumns.cpu)
                BlitzColumn(
                  text: process.memoryBytes.map(ByteText.full) ?? "", width: AppColumns.memory)
              }.id("\(process.processID)")
            }
            if ranked.isEmpty {
              BlitzEmptyRow(
                text: processes.scannedAt == nil ? "Reading processes…" : "No matches",
                isLoading: processes.scannedAt == nil)
            }
          }.padding(.horizontal, 8).padding(.bottom, 12)
        }
        .blitzArrowKeys(
          ranked.map { "\($0.processID)" }, selected: selected.map { "\($0.processID)" } ?? ""
        ) { otherSelection = $0 }
      }
    } detail: {
      if let selected { ProcessDetail(process: selected) }
    }
  }

  // MARK: Background

  @ViewBuilder private var backgroundPage: some View {
    let findings = background.findings.filter {
      query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
    }
    let selected = findings.first { $0.id == otherSelection } ?? findings.first
    BlitzListDetail {
      VStack(spacing: 0) {
        header
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(findings) { finding in
              BlitzListRow(title: finding.title, isSelected: finding.id == selected?.id) {
                otherSelection = finding.id
              } leading: {
                Image(systemName: finding.kind.symbol).font(.system(size: 14))
                  .foregroundStyle(BlitzUI.secondaryText)
              } trailing: {
                BlitzColumn(text: finding.kind.title, width: 130, tone: finding.kind.tone)
                BlitzColumn(text: finding.value ?? "", width: AppColumns.memory)
              }.id(finding.id)
            }
            if findings.isEmpty {
              BlitzEmptyRow(
                text: background.scannedAt == nil
                  ? "Checking what runs in the background…"
                  : query.isEmpty ? "Nothing runs in the background" : "No matches",
                isLoading: background.scannedAt == nil)
            }
          }.padding(.horizontal, 8).padding(.bottom, 12)
        }
        .blitzArrowKeys(findings.map(\.id), selected: selected?.id ?? "") { otherSelection = $0 }
      }
    } detail: {
      if let selected {
        BackgroundDetail(
          finding: selected, message: background.message, onConfirm: { pending = $0 },
          perform: { action in
            background.perform(
              .init(action: action, title: selected.title, resources: processes.resources))
          })
      }
    }
    .task(id: processes.resources.count) { background.scan(processes.resources) }
  }

  // MARK: Problems

  private func problemInput(frozen: Int) -> MacProblems.Input {
    let commands = commands
    let largest = processes.consumers.first { commands.canStop($0) && !$0.isPaused }
    return .init(
      diskAvailable: monitor.snapshot.diskAvailable, diskTotal: monitor.snapshot.diskTotal,
      units: drive.breakdown?.units ?? [], protectedRuntimePaths: drive.protectedRuntimePaths,
      dependencyBytes: storage.readyItems.reduce(0) { $0 + $1.bytes },
      oldFileBytes: storage.oldFiles.totalBytes, ramAvailable: monitor.snapshot.ramAvailable,
      swapBytes: memory.sample?.swapUsed ?? 0, memory: processes.pressure.risk.tone,
      idle: FreeMemoryPlan.idle(
        .init(
          consumers: processes.consumers, activity: processes.activity,
          quittableApps: commands.quittableApps, now: .now)),
      largest: largest.map { ($0, commands.stopTitle($0)) },
      detachedAgents: processes.threads.filter { $0.isDetached && !$0.isPaused },
      agents: AgentBudget.make(
        .init(
          agents: processes.threads, availableBytes: monitor.snapshot.ramAvailable,
          pressure: processes.pressure.risk)),
      runaway: processes.consumers.filter {
        $0.kind != .system && !$0.isPaused && $0.canSignal
          && processes.activity.busy(.init(id: $0.id, now: .now)) >= ConsumerActivity.runawayAfter
      }.max { $0.cpuPercent < $1.cpuPercent },
      frozenApps: frozen, restart: restarts.current,
      stuckBuilds: processes.brakePaused.filter {
        Date.now.timeIntervalSince($0.pausedAt) >= BuildBrakePolicy.stuckAfter
          && processes.pressure.risk >= .warning
      })
  }

  private func perform(_ fix: MacFix, frozen: [MemoryApp]) {
    let commands = commands
    switch fix {
    case .freeDisk(let units):
      let review = DriveConfirmation(units)
      pending = .init(
        title: review.title, message: review.message, confirmTitle: review.confirmTitle,
        perform: { drive.remove(units) })
    case .closeIdle(let idle):
      pending = .init(
        title: idle.count == 1 ? "Close \(idle[0].name)?" : "Close \(idle.count) idle items?",
        message: idle.map { "\($0.name) · \(ByteText.compact($0.memoryBytes))" }.joined(
          separator: "\n")
          + "\n\nNone of these used the CPU in the last 30 minutes. Apps can still show save dialogs.",
        confirmTitle: idle.count == 1 ? "Close" : "Close \(idle.count)",
        perform: { commands.stopAll(idle) })
    case .stop(let consumer): commands.stop(consumer)
    case .pause(let consumer): processes.signal(.init(consumer: consumer, signal: .pause))
    case .quitAgents(let agents):
      for agent in agents { processes.stopThread(agent, force: false) }
    case .unfreeze:
      Task { for report in await recovery.reviveAll(frozen) { memory.recordRecovery(report) } }
    case .openProjects: navigation.page = .projects
    case .dismissRestart(let report): restarts.dismiss(report)
    case .stopBuild(let entry): processes.releaseBrake(.init(entry: entry, stop: true))
    case .openDrive:
      navigation.storagePage = .drive
      navigation.page = .storage
    case .openCleanup(let focus):
      storage.cleanupFocus = focus
      navigation.storagePage = .cleanup
      navigation.page = .storage
    }
  }

  // MARK: Actions

  private func refreshLiveApps() {
    liveApps = RecoveryAppRoster.merge(
      .init(descriptors: MemoryAppProvider().descriptors(), measured: memory.apps))
    regularIDs = RecoveryAppRoster.regularProcessIDs()
    recovery.refreshPermission()
  }

  private func scan(force: Bool) {
    refreshLiveApps()
    let apps = liveApps
    Task { await recovery.scan(apps, force: force) }
  }

  private func unfreeze(_ app: MemoryApp) {
    Task { if let report = await recovery.revive(app) { memory.recordRecovery(report) } }
  }

  private func runForceQuit(_ app: MemoryApp) {
    Task {
      if let message = await forceQuit.runAndDescribe(app) { recovery.status = message }
      memory.refresh()
      monitor.refresh()
      processes.refresh()
      scan(force: true)
    }
  }
}

enum AppColumns {
  static let state: CGFloat = 112
  static let cpu: CGFloat = 54
  static let memory: CGFloat = 70
}

/// The picture macOS uses for this model of Mac.
struct MacIcon: View {
  let size: CGFloat

  var body: some View {
    Image(nsImage: NSImage(named: NSImage.computerName) ?? NSImage()).resizable().scaledToFit()
      .frame(width: size, height: size).accessibilityHidden(true)
  }
}

struct AppRowIcon: View {
  let row: AppRow
  let size: CGFloat

  var body: some View {
    switch row.content {
    case .consumer(let consumer) where consumer.kind == .workload && consumer.directory != nil:
      ProjectIcon(
        directory: consumer.directory ?? "", processName: "", size: size,
        fallbackSymbol: "terminal")
    case .consumer(let consumer) where consumer.kind == .system:
      Image(systemName: "applelogo").font(.system(size: size * 0.6))
        .foregroundStyle(BlitzUI.secondaryText).frame(width: size, height: size)
    case .consumer(let consumer):
      ApplicationIcon(
        source: row.app.map { .file($0.bundleURL.path) } ?? .name(consumer.iconName), size: size,
        fallback: consumer.kind == .app ? "app" : "terminal")
    case .app:
      ApplicationIcon(source: .file(row.app?.bundleURL.path ?? ""), size: size, fallback: "app")
    case .crash(let crash):
      ApplicationIcon(source: .file(crash.bundleURL.path), size: size, fallback: "app")
    case .system(let process):
      if let bundle = ResourceOwnership.appBundle(process.executable) {
        ApplicationIcon(source: .file(bundle), size: size, fallback: "app")
      } else {
        Image(
          systemName: SystemProcessNames.isSystem(process.executable) ? "applelogo" : "terminal"
        ).font(.system(size: size * 0.6)).foregroundStyle(BlitzUI.secondaryText)
          .frame(width: size, height: size)
      }
    }
  }
}
