import AppKit
import Darwin
import Foundation

struct DevProcessScanner: Sendable {
  func snapshot() async -> DevProcessSnapshot {
    let startedAt = Date().timeIntervalSince1970
    var problems: [String] = []
    func value<Value>(_ read: ProblemRead<Value>) -> Value {
      switch read.result {
      case .success(let value): return value
      case .failure(let error):
        problems.append("Couldn't read \(read.subject): \(error.reason).")
        return read.fallback
      }
    }
    let (records, footprints) = NativeProcessRecords.shared.read()
    if records.isEmpty { problems.append("Couldn't read running processes.") }

    // Start the app lookup once the process list is known. A stop still checks running
    // apps again. Identity checks wait for the first executable and listener observations.
    async let runningApps = LeftoverProcessFinder.RunningApps.snapshot()
    async let listenerRead = ProcessListeners.read(records.map(\.processID))
    async let executableRead = Dictionary(
      records.compactMap { record in
        ProcessExecutable.path(record.processID).map { (record.processID, $0) }
      }, uniquingKeysWith: { first, _ in first })
    let workingDirectories = Dictionary(
      records.compactMap { record in
        ProcessWorkingDirectory.read(record.processID).map { (record.processID, $0) }
      }, uniquingKeysWith: { first, _ in first })

    let executables = await executableRead
    async let ownership = ResourceOwnership.processes(
      .init(
        records: records, directories: workingDirectories, footprints: footprints,
        executables: executables))
    // If macOS refused part of a table, retry the whole listing with the system tool.
    let portsByProcess =
      (await listenerRead)
      ?? value(
        .init(
          result: DeveloperCommand.run(ProcessCommands.listeningPorts)
            .readMatches(ProjectProcessParser.listeningPorts),
          subject: "listening ports", fallback: [:]))

    async let verifiedIdentities = Dictionary(
      records.compactMap { process -> (Int32, DevProcessIdentity)? in
        guard let identity = DevProcessIdentity.read(process.processID),
          Double(identity.process.startSeconds) + Double(identity.process.startMicroseconds)
            / 1_000_000 < startedAt
        else { return nil }
        return (process.processID, identity)
      }, uniquingKeysWith: { first, _ in first })

    var processes: [DevProcess] = []
    for record in records {
      let classified = DevProcessClassifier.classify(
        DevProcessClassificationInput(
          record: record,
          listeningPorts: portsByProcess[record.processID, default: []],
          workingDirectory: workingDirectories[record.processID],
          memoryBytes: footprints[record.processID]
        )
      )
      if let classified {
        processes.append(classified)
      }
    }

    let sorted = dedupeListeners(processes).sorted { left, right in
      if left.kind.group != right.kind.group {
        return left.kind.group.rawValue < right.kind.group.rawValue
      }

      if left.kind != right.kind {
        return left.kind.rawValue < right.kind.rawValue
      }

      return left.memoryBytes > right.memoryBytes
    }

    let resources = await ownership
    async let workspaceRoots = WorkspaceCatalog.resolveRoots(
      .init(resources: resources, processes: sorted, preferences: []))
    async let groups = ResourceOwnership.groups(resources)
    let identities = await verifiedIdentities
    let startTimes = identities.mapValues {
      Double($0.process.startSeconds) + Double($0.process.startMicroseconds) / 1_000_000
    }
    let stopped = Set(identities.compactMap { $0.value.process.stopped ? $0.key : nil })
    let threads = AIThreadGrouping.threads(
      AIThreadInput(
        records: records, directories: workingDirectories, footprints: footprints,
        startTimes: startTimes,
        home: FileManager.default.homeDirectoryForCurrentUser.path,
        stoppedIDs: stopped))
    let enriched = AIThreadNames.enrich(
      .init(
        threads: threads, records: records,
        startTimes: startTimes, home: FileManager.default.homeDirectoryForCurrentUser))
    async let consumers = ResourceConsumers.build(
      .init(threads: enriched, resources: resources, stopped: stopped))

    let leftovers = LeftoverProcessFinder.find(
      .init(
        records: records, executables: executables, directories: workingDirectories,
        footprints: footprints, identities: identities, apps: await runningApps,
        excludedIDs: Set(threads.flatMap(\.processIDs)),
        keptRunningRoots: WorkspacePreferences.load().filter(\.keepRunning).map(\.directory)))
    return await DevProcessSnapshot(
      processes: sorted,
      cpuProcesses: CPUProcessRanking.ranked(
        .init(records: records, workingDirectories: workingDirectories, executables: executables)),
      identities: identities,
      threads: enriched,
      resources: resources, groups: groups, consumers: consumers, workspaceRoots: workspaceRoots,
      leftovers: value(
        .init(
          result: leftovers, subject: "the background jobs macOS manages", fallback: [])),
      problems: problems)
  }

  private func dedupeListeners(_ processes: [DevProcess]) -> [DevProcess] {
    let byID = Dictionary(
      processes.map { ($0.processID, $0) }, uniquingKeysWith: { first, _ in first })
    return processes.filter { process in
      guard process.kind == .listener || process.kind == .devServer else {
        return true
      }

      if let parent = byID[process.parentProcessID],
        parent.listeningPorts == process.listeningPorts, !parent.listeningPorts.isEmpty
      {
        return false
      }

      return true
    }
  }

}

/// One listing read during a scan, with what to use and what to say when it could not be read.
private struct ProblemRead<Value> {
  let result: Result<Value, CommandReadError>
  let subject: String
  let fallback: Value
}

enum ProcessExecutable {
  static func path(_ processID: Int32) -> String? {
    var buffer = [CChar](repeating: 0, count: 4096)
    guard proc_pidpath(processID, &buffer, UInt32(buffer.count)) > 0 else { return nil }
    return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
  }
}

struct DevProcessSummary: Equatable, Sendable {
  let claudeCount: Int
  let codexCount: Int
  let agentCount: Int
  let serverCount: Int
  let shellCount: Int
  let ports: [Int]

  init(processes: [DevProcess]) {
    claudeCount = processes.filter { process in process.kind == .claudeCode }.count
    codexCount = processes.filter { process in process.kind == .codex }.count
    agentCount = processes.filter { process in process.kind == .aiAgent }.count
    serverCount = processes.filter { process in process.kind.group == .servers }.count
    shellCount = processes.filter { process in process.kind == .shell }.count
    ports = Array(Set(processes.flatMap(\.listeningPorts))).sorted()
  }
}
