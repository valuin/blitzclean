import SwiftUI

/// The selected app, AI session or tool: what it uses and what can be done with it.
struct AppDetail: View {
  let row: AppRow
  let commands: ConsumerCommands
  let thread: AIThread?
  @ObservedObject var recovery: AppRecoveryModel
  @ObservedObject var forceQuit: ForceQuitModel
  let message: String?
  let onConfirm: (PendingProcessAction) -> Void
  let onUnfreeze: (MemoryApp) -> Void
  let onForceQuit: (MemoryApp) -> Void
  @State private var origin: ProcessOrigin?

  private var consumer: ResourceConsumer? {
    if case .consumer(let consumer) = row.content { return consumer }
    return nil
  }

  private var candidate: MemoryCandidate? { consumer.flatMap(commands.app) }
  private var app: MemoryApp? { row.app ?? candidate?.app }

  var body: some View {
    VStack(alignment: .leading, spacing: 22) {
      BlitzDetailHeader(title: row.name, status: status, tone: row.state?.tone ?? .muted) {
        AppRowIcon(row: row, size: 48)
      }
      BlitzFacts(facts)
      if let note { BlitzDetailNote(note) }
      actions
      if let message { BlitzStatusLine(text: message, tone: .working) }
    }
    .task(id: row.id) { origin = app.flatMap { ProcessOrigin.read($0.processID) } }
  }

  // MARK: Text

  private var status: String? {
    if case .crash(let crash) = row.content {
      return "\(crash.report == nil ? "Quit" : "Crashed") "
        + crash.date.formatted(.relative(presentation: .named))
    }
    if let title = row.state?.title { return title }
    return consumer?.kind == .aiSession && consumer?.name != thread?.tool.title
      ? thread?.tool.title : nil
  }

  private var facts: [(String, String?)] {
    let count = consumer?.processIDs.count
    return [
      ("Memory", row.memory.map(ByteText.full)),
      ("CPU", row.cpu.map(CPUText.percent)),
      ("Processes", count.map { "\($0)" }),
      ("Project", thread?.project),
      ("Folder", (consumer?.directory).map { HomePath.short($0) }),
      ("Runs in", thread?.hostName ?? thread?.terminal),
      (
        "Also runs",
        thread.flatMap {
          $0.delegatedTools.isEmpty ? nil : $0.delegatedTools.joined(separator: ", ")
        }
      ),
      ("Tool", origin?.tool),
      ("Started by", origin.flatMap { $0.orphaned ? nil : $0.tool == nil ? nil : $0.launcher }),
      (
        "Running for",
        (thread?.startedAt ?? app?.launchDate ?? origin?.startedAt).map { DurationText.since($0) }
      ),
    ]
  }

  private var note: String? {
    if let text = app.flatMap({ commands.memory.quitMessages[$0.id] }) { return text }
    if row.isFrozen { return row.health?.detail }
    if case .system(let process) = row.content {
      return SystemProcessNames.describe(
        .init(name: process.name, executable: process.executable)
      ).detail
    }
    guard let consumer else { return nil }
    switch consumer.kind {
    case .system:
      return "Spotlight, iCloud, Photos and other services. macOS manages them."
    case .aiSession where thread?.isDetached == true && !consumer.isPaused:
      return "Its terminal closed, so nothing uses this session any more."
    case .aiSession, .workload:
      return consumer.isPaused ? "It uses no CPU while paused, but keeps its memory." : nil
    case .app:
      return app?.isTerminationEligible == true
        ? nil : app?.protectionReason ?? "macOS keeps this app open."
    }
  }

  // MARK: Actions

  private var isBusy: Bool {
    consumer.map(commands.isBusy) == true
      || app.map { commands.memory.isActing(on: $0) || forceQuit.activeApp?.id == $0.id } == true
  }

  private var isUnfreezing: Bool {
    app.map { recovery.activity(for: $0) == .reviving } == true
  }

  @ViewBuilder private var actions: some View {
    VStack(alignment: .leading, spacing: 8) {
      if case .crash(let crash) = row.content {
        BlitzDetailButton(title: "Reopen", emphasis: .accent) { recovery.reopen(crash) }
        BlitzDetailButton(title: "Dismiss") { recovery.dismiss(crash) }
      } else if row.isFrozen, let app = row.app {
        BlitzDetailButton(title: "Unfreeze", emphasis: .accent, isBusy: isUnfreezing) {
          onUnfreeze(app)
        }.disabled(isBusy)
        if app.isTerminationEligible {
          BlitzDetailButton(title: "Force quit", role: .destructive) { confirmForceQuit(app) }
            .disabled(isUnfreezing || isBusy)
        }
      } else if let consumer, consumer.canSignal {
        sessionButtons(consumer)
      } else if let app, app.isTerminationEligible {
        BlitzDetailButton(title: "Quit", isBusy: isBusy) {
          if let consumer { commands.stop(consumer) } else { quit(app) }
        }
      }
      if hasMenu {
        BlitzActionMenu(label: "More actions for \(row.name)", title: "More") { menu }
          .disabled(isBusy || isUnfreezing)
      }
    }
  }

  @ViewBuilder private func sessionButtons(_ consumer: ResourceConsumer) -> some View {
    if consumer.isPaused {
      BlitzDetailButton(title: "Resume", emphasis: .accent, isBusy: isBusy) {
        commands.processes.signal(.init(consumer: consumer, signal: .resume))
      }
      BlitzDetailButton(title: "Stop") { commands.stop(consumer) }.disabled(isBusy)
    } else {
      BlitzDetailButton(title: "Stop", isBusy: isBusy) { commands.stop(consumer) }
        .help("Ends it and frees its memory.")
      BlitzDetailButton(title: "Pause") {
        commands.processes.signal(.init(consumer: consumer, signal: .pause))
      }.disabled(isBusy).help("Stops using the CPU and keeps its memory. Resume continues it.")
    }
  }

  private var hasMenu: Bool { consumer.map { $0.kind != .system } ?? (app != nil) }

  @ViewBuilder private var menu: some View {
    if let consumer, consumer.canSignal || candidate != nil {
      let isLow = commands.processes.backgrounded.contains(consumer.id)
      Button {
        commands.processes.setBackground(.init(consumer: consumer, background: !isLow))
      } label: {
        MenuCheckLabel(title: "Low priority", isOn: isLow)
      }
    }
    if let app {
      Button("Show in Finder") { Finder.reveal(app.bundleURL.path) }
    } else if let directory = consumer?.directory {
      Button("Show folder in Finder") { Finder.reveal(directory) }
    }
    if let ids = consumer?.processIDs ?? app.map({ [$0.processID] }) {
      Button(ids.count == 1 ? "Copy process ID" : "Copy process IDs") {
        Pasteboard.copy(ids.map(String.init).joined(separator: " "))
      }
    }
    if let candidate, candidate.app.protectionReason == nil {
      Divider()
      ForEach(MemoryAppPolicy.allCases, id: \.self) { policy in
        Button {
          commands.memory.setPolicy(.init(app: candidate.app, policy: policy))
        } label: {
          MenuCheckLabel(title: policy.title, isOn: candidate.policy == policy)
        }
      }
    }
    if let consumer, consumer.canSignal {
      Divider()
      Button("Force quit…", role: .destructive) {
        onConfirm(
          .init(
            title: "Force quit \(consumer.name)?",
            message: "It ends at once and loses unsaved work.", confirmTitle: "Force Quit",
            perform: {
              commands.processes.signal(.init(consumer: consumer, signal: .forceQuit))
            }))
      }
    } else if !row.isFrozen, let app, app.isTerminationEligible {
      Divider()
      Button("Force quit…", role: .destructive) { confirmForceQuit(app) }
    }
  }

  private func quit(_ app: MemoryApp) {
    let commands = commands
    Task {
      await commands.memory.quit(app)
      commands.processes.refresh()
    }
  }

  private func confirmForceQuit(_ app: MemoryApp) {
    onConfirm(
      .init(
        title: "Force quit \(app.name)?", message: "Unsaved changes in \(app.name) are lost.",
        confirmTitle: "Force Quit", perform: { onForceQuit(app) }))
  }
}

struct ProcessDetail: View {
  let process: ResourceProcess

  var body: some View {
    VStack(alignment: .leading, spacing: 22) {
      BlitzDetailHeader(
        title: process.name,
        status: process.owner == process.name ? nil : "Part of \(process.owner)",
        tone: .muted
      ) {
        ApplicationIcon(source: .process(process.processID), size: 48, fallback: "terminal")
      }
      BlitzFacts([
        ("Memory", process.memoryBytes.map(ByteText.full) ?? "Not readable"),
        ("CPU", CPUText.percent(process.cpuPercent)),
        ("Process ID", "\(process.processID)"),
        ("Folder", process.directory.map { HomePath.short($0) }),
        ("Program", process.executable.isEmpty ? nil : process.executable),
      ])
      VStack(spacing: 8) {
        BlitzDetailButton(title: "Copy process ID") { Pasteboard.copy("\(process.processID)") }
        if !process.executable.isEmpty {
          BlitzDetailButton(title: "Show in Finder") { Finder.reveal(process.executable) }
        }
      }
    }
  }
}

/// Something that runs without anyone starting it, and how to turn it off.
struct BackgroundDetail: View {
  let finding: BackgroundFinding
  let message: String?
  let onConfirm: (PendingProcessAction) -> Void
  let perform: (BackgroundFinding.Action) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 22) {
      BlitzDetailHeader(title: finding.title, status: finding.kind.title, tone: finding.kind.tone) {
        BlitzIconTile(symbol: finding.kind.symbol, tone: .muted, size: 48)
      }
      BlitzFacts([(finding.kind == .diskWriter ? "Written" : "Memory", finding.value)])
      BlitzDetailNote(finding.detail)
      switch finding.action {
      case .turnOff(let service)?:
        BlitzDetailButton(title: "Turn off") {
          onConfirm(
            .init(
              title: "Turn off \(service.command)?",
              message:
                "It stops now and no longer starts at login. To turn it on again, move its file "
                + "back from LaunchAgents/\(BackgroundLoadActions.disabledFolder).",
              confirmTitle: "Turn Off", perform: { perform(.turnOff(service)) }))
        }
      case .quit(let id)?: BlitzDetailButton(title: "Quit") { perform(.quit(id)) }
      case .reveal(let path)?:
        BlitzDetailButton(title: "Show report in Finder") { perform(.reveal(path)) }
      case nil: EmptyView()
      }
      if let message { BlitzStatusLine(text: message, tone: .working) }
    }
  }
}

extension BackgroundFinding.Kind {
  var title: String {
    switch self {
    case .memoryCleaner: "Memory cleaner"
    case .virtualMachine: "Virtual machine"
    case .loginService: "Starts at login"
    case .failingJob: "Keeps failing"
    case .agentTools: "Repeated tool"
    case .diskWriter: "Heavy disk writes"
    }
  }

  var tone: BlitzStatusTone { self == .failingJob ? .warning : .muted }
}
