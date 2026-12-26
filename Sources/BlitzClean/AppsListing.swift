import Foundation

enum AppListMode: String, CaseIterable {
  case apps = "Apps"
  case processes = "Processes"
  case background = "Background"
}

enum AppSort: Equatable {
  case name, cpu, memory
}

/// The one word or two a row shows beside its name; nil when there is nothing to notice.
struct AppState: Equatable {
  let title: String
  let tone: BlitzStatusTone
  var needsAttention: Bool { tone == .warning || tone == .critical }
}

/// What the recovery checks say about a running app.
struct AppHealth {
  let state: AppState?
  /// Unfreeze can help: the app is stopped, ignores its window, or the last try failed.
  let isFrozen: Bool
  let detail: String?

  init(outcome: RecoveryOutcome?, health: RecoveryHealth?, detail: String?) {
    self.detail = detail
    switch (outcome, health) {
    case (.revived?, _):
      (state, isFrozen) = (.init(title: "Unfrozen", tone: .muted), false)
    case (.alreadyRunning?, _):
      (state, isFrozen) = (nil, false)
    case (.stillStopped?, _):
      (state, isFrozen) = (.init(title: "Still frozen", tone: .warning), true)
    case (.failed?, _):
      (state, isFrozen) = (.init(title: "Couldn't unfreeze", tone: .warning), true)
    case (.notResponding?, _), (_, .unresponsive?):
      (state, isFrozen) = (.init(title: "Not responding", tone: .warning), true)
    case (_, .stopped?):
      (state, isFrozen) = (.init(title: "Frozen", tone: .warning), true)
    default:
      (state, isFrozen) = (nil, false)
    }
  }
}

struct AppRow: Identifiable {
  enum Content {
    /// An app, AI session or project tool that is using memory or CPU.
    case consumer(ResourceConsumer)
    /// A Dock app too small to be measured as a consumer.
    case app
    case crash(RecentCrash)
    /// One macOS process, listed on its own while sorting by CPU.
    case system(LiveCPUProcess)
  }

  let id: String
  let name: String
  let content: Content
  let state: AppState?
  let cpu: Double?
  let memory: UInt64?
  /// The running app behind the row, when it is one BlitzClean can unfreeze.
  let app: MemoryApp?
  let health: AppHealth?

  var isFrozen: Bool { health?.isFrozen == true }
}

enum AppsListing {
  static let macID = "mac"

  struct Input {
    let consumers: [ResourceConsumer]
    let threads: [String: AIThread]
    let activity: ConsumerActivity
    let lowPriority: Set<String>
    /// Dock apps, plus any other app while it is frozen, with what the last check found.
    let apps: [(app: MemoryApp, health: AppHealth)]
    let crashes: [RecentCrash]
    let system: [LiveCPUProcess]
    let query: String
    let sort: AppSort
    let now: Date
  }

  static func rows(_ input: Input) -> [AppRow] {
    var matched: Set<Int32> = []
    var rows: [AppRow] = []
    for consumer in input.consumers {
      if consumer.kind == .system, input.sort == .cpu, !input.system.isEmpty { continue }
      let owner =
        consumer.kind != .app
        ? nil
        : input.apps.first {
          consumer.processIDs.contains($0.app.processID) || $0.app.name == consumer.name
        }
      if let owner { matched.insert(owner.app.processID) }
      rows.append(
        AppRow(
          id: consumer.id, name: consumer.name, content: .consumer(consumer),
          state: owner?.health.state ?? state(consumer, input),
          cpu: consumer.cpuPercent, memory: consumer.memoryBytes, app: owner?.app,
          health: owner?.health))
    }
    for (app, health) in input.apps where !matched.contains(app.processID) {
      rows.append(
        AppRow(
          id: "app:\(app.processID)", name: app.name, content: .app, state: health.state,
          cpu: nil, memory: app.memoryBytes > 0 ? app.memoryBytes : nil, app: app,
          health: health))
    }
    for crash in input.crashes {
      rows.append(
        AppRow(
          id: "crash:" + crash.id, name: crash.name, content: .crash(crash),
          state: crash.report == nil
            ? .init(title: "Quit", tone: .muted) : .init(title: "Crashed", tone: .warning),
          cpu: nil, memory: nil, app: nil, health: nil))
    }
    if input.sort == .cpu {
      let owned = Set(input.consumers.filter { $0.kind != .system }.flatMap(\.processIDs))
      for process in input.system where process.percent >= 3 && !owned.contains(process.id) {
        let name = SystemProcessNames.describe(
          .init(name: process.name, executable: process.executable)
        ).title
        rows.append(
          AppRow(
            id: "system:\(process.id)", name: name, content: .system(process), state: nil,
            cpu: process.percent, memory: nil, app: nil, health: nil))
      }
    }
    return rows.filter { matches($0, input) }.sorted { precedes($0, $1, by: input.sort) }
  }

  private static func state(_ consumer: ResourceConsumer, _ input: Input) -> AppState? {
    if consumer.isPaused { return .init(title: "Paused", tone: .warning) }
    if consumer.threadID.flatMap({ input.threads[$0] })?.isDetached == true {
      return .init(title: "Terminal closed", tone: .warning)
    }
    guard consumer.kind != .system else { return nil }
    let busy = input.activity.busy(.init(id: consumer.id, now: input.now))
    if busy >= ConsumerActivity.runawayAfter {
      return .init(title: "Busy \(DurationText.short(busy))", tone: .warning)
    }
    let idle = input.activity.idle(.init(id: consumer.id, now: input.now))
    if idle >= ConsumerActivity.idleAfter {
      return .init(title: "Idle \(DurationText.short(idle))", tone: .muted)
    }
    return input.lowPriority.contains(consumer.id)
      ? .init(title: "Low priority", tone: .muted) : nil
  }

  private static func matches(_ row: AppRow, _ input: Input) -> Bool {
    guard !input.query.isEmpty else { return true }
    if row.name.localizedCaseInsensitiveContains(input.query) { return true }
    guard case .consumer(let consumer) = row.content else { return false }
    return consumer.directory?.localizedCaseInsensitiveContains(input.query) == true
      || consumer.threadID.flatMap { input.threads[$0] }?.matches(input.query) == true
  }

  /// Rows that need the user stay on top in every order.
  private static func precedes(_ left: AppRow, _ right: AppRow, by sort: AppSort) -> Bool {
    let attention = (left.state?.needsAttention == true, right.state?.needsAttention == true)
    if attention.0 != attention.1 { return attention.0 }
    switch sort {
    case .cpu where left.cpu != right.cpu: return (left.cpu ?? -1) > (right.cpu ?? -1)
    case .memory where left.memory != right.memory: return (left.memory ?? 0) > (right.memory ?? 0)
    default:
      let order = left.name.localizedStandardCompare(right.name)
      return order == .orderedSame ? left.id < right.id : order == .orderedAscending
    }
  }
}

enum DurationText {
  /// The largest unit only, such as "55d" or "12m", for a list column.
  static func short(_ seconds: TimeInterval) -> String {
    let minutes = max(1, Int(seconds / 60))
    if minutes < 60 { return "\(minutes)m" }
    return minutes < 24 * 60 ? "\(minutes / 60)h" : "\(minutes / (24 * 60))d"
  }

  /// Up to two units, such as "2h 5m".
  static func since(_ date: Date, now: Date = .now) -> String {
    let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
    if minutes < 60 { return "\(minutes)m" }
    if minutes < 24 * 60 { return "\(minutes / 60)h \(minutes % 60)m" }
    return "\(minutes / (24 * 60))d \(minutes / 60 % 24)h"
  }
}
