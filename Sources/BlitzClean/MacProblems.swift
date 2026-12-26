import Foundation

/// What a problem's button does. The view performs it; building problems never touches a model.
enum MacFix {
  case freeDisk([DriveUnit])
  case closeIdle([ResourceConsumer])
  case stop(ResourceConsumer)
  case pause(ResourceConsumer)
  case quitAgents([AIThread])
  case unfreeze
  case openProjects
  case dismissRestart(RestartReport)
  case stopBuild(BuildBrakeEntry)
  case openDrive
  case openCleanup(StorageCleanupFocus)
}

struct MacLink {
  let title: String
  let fix: MacFix
}

/// Something wrong with the Mac right now, said plainly, with the one button that fixes it.
struct MacProblem: Identifiable {
  let id: String
  /// The problem, such as "Your disk is almost full".
  let title: String
  /// Why it matters and what the button does, in one sentence.
  let detail: String
  /// 2 when the Mac is already struggling, 1 when it soon will, 0 when it is only worth doing.
  let urgency: Int
  let fixTitle: String
  let fix: MacFix
  /// Smaller follow-ups that need a look first, shown as quiet links.
  let more: [MacLink]
}

enum MacProblems {
  /// Everything the problems are decided from, read once per render.
  struct Input {
    let diskAvailable: UInt64
    let diskTotal: UInt64
    let units: [DriveUnit]
    /// iOS downloads macOS protects; named, never offered.
    let protectedRuntimePaths: Set<String>
    let dependencyBytes: UInt64
    let oldFileBytes: UInt64
    let ramAvailable: UInt64
    let swapBytes: UInt64
    let memory: BlitzStatusTone
    let idle: [ResourceConsumer]
    /// The largest memory user that can be stopped, with its verb (Quit or Stop).
    let largest: (consumer: ResourceConsumer, verb: String)?
    let detachedAgents: [AIThread]
    let agents: AgentBudget
    /// A program pinned at high CPU for minutes.
    let runaway: ResourceConsumer?
    let frozenApps: Int
    /// The last restart nobody dismissed, from the kernel's panic report.
    let restart: RestartReport?
    /// Builds paused so long that memory can no longer release them.
    let stuckBuilds: [BuildBrakeEntry]
  }

  static func make(_ input: Input) -> [MacProblem] {
    order(
      [
        restart(input), stuckBuild(input), disk(input), memory(input), agents(input), cpu(input),
        apps(input),
      ].compactMap { $0 })
  }

  /// The worst problem first; ties keep the order they were found in (disk, memory, agents, CPU, apps).
  static func order(_ problems: [MacProblem]) -> [MacProblem] {
    problems.enumerated().sorted {
      $0.element.urgency != $1.element.urgency
        ? $0.element.urgency > $1.element.urgency : $0.offset < $1.offset
    }.map(\.element)
  }

  private static func restart(_ input: Input) -> MacProblem? {
    guard let report = input.restart else { return nil }
    let brake =
      BuildBrakePolicy.enabled
      ? "" : " Settings can pause builds before memory runs out."
    return MacProblem(
      id: "restart", title: report.title,
      detail: (report.memoryRanOut
        ? "Most memory was held by \(report.summary)." : "\(report.reason).")
        + (report.memoryRanOut ? brake : ""),
      urgency: 1, fixTitle: "Dismiss", fix: .dismissRestart(report), more: [])
  }

  private static func stuckBuild(_ input: Input) -> MacProblem? {
    guard let entry = input.stuckBuilds.max(by: { $0.process.footprint < $1.process.footprint })
    else { return nil }
    let size = ByteText.compact(entry.process.footprint)
    return MacProblem(
      id: "stuck-build",
      title: "\(entry.process.label) is paused and holds \(size)",
      detail:
        "Memory is still too short to resume it. Stopping frees the memory and loses the "
        + "unfinished build.",
      urgency: 2, fixTitle: "Stop build", fix: .stopBuild(entry), more: [])
  }

  static func urgency(_ tone: BlitzStatusTone) -> Int {
    switch tone {
    case .critical: 2
    case .warning: 1
    case .good, .working, .muted: 0
    }
  }

  static func diskTone(_ input: Input) -> BlitzStatusTone {
    diskTone(available: input.diskAvailable, total: input.diskTotal)
  }

  /// The same rule as the menu bar and sidebar: free bytes against the 30 GB reserve, not a percentage.
  static func diskTone(available: UInt64, total: UInt64) -> BlitzStatusTone {
    let tone = BlitzStatusTone.forDisk(DiskCapacityInput(available: available, total: total))
    return tone == .muted ? .good : tone
  }

  /// Rebuildable things deleted together with one confirmation: old listed simulators, caches and the Trash.
  static func safeDiskUnits(_ input: Input) -> [DriveUnit] {
    let runtimes = input.units.filter {
      $0.removal == .simulatorRuntime && !input.protectedRuntimePaths.contains($0.paths.first ?? "")
    }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    let trash = input.units.filter { $0.removal == .emptyTrash && $0.bytes >= 100_000_000 }
    let cacheUnits = input.units.filter {
      $0.group == .caches && $0.removal == .deleteContents && $0.bytes > 0
    }
    let caches = total(cacheUnits) >= 500_000_000 ? cacheUnits : []
    return Array(runtimes.dropLast()) + caches + trash
  }

  private static func disk(_ input: Input) -> MacProblem? {
    let tone = diskTone(input)
    let safe = safeDiskUnits(input)
    let safeBytes = total(safe)
    guard tone != .good || safeBytes >= 10_000_000_000 else { return nil }
    let free = ByteText.compact(input.diskAvailable)
    let protected = input.units.filter {
      input.protectedRuntimePaths.contains($0.paths.first ?? "")
    }
    let protectedNote =
      protected.isEmpty
      ? ""
      : " macOS refused to remove \(protected.map(\.title).joined(separator: " and "))."
    let caches = safe.filter { $0.group == .caches }
    var more: [MacLink] = []
    if input.dependencyBytes >= 1_000_000_000 {
      more.append(
        .init(
          title: "Review \(ByteText.compact(input.dependencyBytes)) of unused node_modules",
          fix: .openCleanup(.projects)))
    }
    if input.oldFileBytes >= 500_000_000 {
      more.append(
        .init(
          title: "Review \(ByteText.compact(input.oldFileBytes)) of old downloads",
          fix: .openCleanup(.oldFiles)))
    }
    let title =
      switch tone {
      case .critical: "Your disk is almost full"
      case .warning: "Your disk is getting full"
      case .good, .working, .muted: "Free up disk space"
      }
    guard !safe.isEmpty else {
      return MacProblem(
        id: "disk", title: title,
        detail: "\(free) free."
          + protectedNote,
        urgency: urgency(tone), fixTitle: "Open Storage", fix: .openDrive,
        more: more)
    }
    return MacProblem(
      id: "disk", title: title,
      detail: "\(free) free. Deletes caches, old simulators and the Trash."
        + protectedNote,
      urgency: urgency(tone),
      // Caches keep what apps have open or used recently, so their size is an upper bound.
      fixTitle: caches.isEmpty
        ? "Free \(ByteText.compact(safeBytes))" : "Free up to \(ByteText.compact(safeBytes))",
      fix: .freeDisk(safe), more: more)
  }

  private static func memory(_ input: Input) -> MacProblem? {
    let idleBytes = input.idle.reduce(0) { $0 + $1.memoryBytes }
    let isShort = input.memory == .warning || input.memory == .critical
    guard isShort || idleBytes >= 2_000_000_000 else { return nil }
    let title =
      switch input.memory {
      case .critical: "Memory is full"
      case .warning: "Memory is running low"
      case .good, .working, .muted: "Idle apps hold memory"
      }
    let state =
      input.swapBytes >= 1_073_741_824
      ? "\(ByteText.compact(input.ramAvailable)) free and \(ByteText.compact(input.swapBytes)) "
        + "moved to disk, which slows every app."
      : "\(ByteText.compact(input.ramAvailable)) free."
    var more: [MacLink] = []
    if !input.detachedAgents.isEmpty {
      let bytes = input.detachedAgents.reduce(0) { $0 + $1.memoryBytes }
      more.append(
        .init(
          title:
            "Quit \(input.detachedAgents.count == 1 ? "1 AI session" : "\(input.detachedAgents.count) AI sessions") with a closed terminal to free \(ByteText.compact(bytes))",
          fix: .quitAgents(input.detachedAgents)))
    }
    if !input.idle.isEmpty {
      return MacProblem(
        id: "memory", title: title,
        detail: state
          + (input.idle.count == 1
            ? " \(input.idle[0].name) has been idle for 30 minutes."
            : " \(input.idle.count) apps and sessions have been idle for 30 minutes."),
        urgency: urgency(input.memory),
        fixTitle: "Close idle to free \(ByteText.compact(idleBytes))",
        fix: .closeIdle(input.idle), more: more)
    }
    if let largest = input.largest {
      return MacProblem(
        id: "memory", title: title,
        detail: state
          + " \(largest.consumer.name) uses the most: \(ByteText.compact(largest.consumer.memoryBytes)).",
        urgency: urgency(input.memory), fixTitle: "\(largest.verb) \(short(largest.consumer.name))",
        fix: .stop(largest.consumer), more: more)
    }
    return MacProblem(
      id: "memory", title: title, detail: state,
      urgency: urgency(input.memory), fixTitle: "Open Projects", fix: .openProjects, more: more)
  }

  private static func agents(_ input: Input) -> MacProblem? {
    let budget = input.agents
    guard budget.sessions > 0, budget.room == 0 else { return nil }
    return MacProblem(
      id: "agents", title: "\(budget.sessions) AI agents are running",
      detail:
        "They hold \(ByteText.compact(budget.memoryBytes)). There is no memory left for another one.",
      urgency: 1, fixTitle: "Open Projects", fix: .openProjects, more: [])
  }

  private static func cpu(_ input: Input) -> MacProblem? {
    guard let busy = input.runaway else { return nil }
    return MacProblem(
      id: "cpu", title: "\(busy.name) keeps the CPU busy",
      detail: "It has used \(CPUText.cores(busy.cpuPercent)) for over 5 minutes. "
        + "Pausing keeps its work.",
      urgency: 1, fixTitle: "Pause \(short(busy.name))", fix: .pause(busy), more: [])
  }

  private static func apps(_ input: Input) -> MacProblem? {
    guard input.frozenApps > 0 else { return nil }
    return MacProblem(
      id: "apps",
      title: input.frozenApps == 1 ? "An app is frozen" : "\(input.frozenApps) apps are frozen",
      detail: "Unfreezing keeps their open work.", urgency: 2,
      fixTitle: input.frozenApps == 1 ? "Unfreeze" : "Unfreeze all", fix: .unfreeze, more: [])
  }

  private static func total(_ units: [DriveUnit]) -> UInt64 { units.reduce(0) { $0 + $1.bytes } }

  private static func short(_ name: String) -> String {
    name.count > 18 ? String(name.prefix(17)) + "…" : name
  }
}
