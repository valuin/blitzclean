import AppKit
import SwiftUI

/// An action waiting for inline confirmation at the bottom of the page.
struct PendingProcessAction {
  let title: String
  let message: String
  let confirmTitle: String
  let perform: () -> Void
}

/// Runs the actions offered on consumer rows, routing apps through their quit flow and the rest through signals.
@MainActor
struct ConsumerCommands {
  let processes: DevProcessModel
  let memory: MemoryRescueModel

  func app(_ consumer: ResourceConsumer) -> MemoryCandidate? {
    guard consumer.kind == .app else { return nil }
    return memory.candidates.first { $0.app.name == consumer.name }
  }

  var quittableApps: Set<String> {
    Set(
      memory.candidates.filter { $0.app.isTerminationEligible && !$0.app.isActive }
        .map(\.app.name))
  }

  func canStop(_ consumer: ResourceConsumer) -> Bool {
    consumer.canSignal || app(consumer)?.app.isTerminationEligible == true
  }

  func stopTitle(_ consumer: ResourceConsumer) -> String {
    consumer.kind == .app ? "Quit" : "Stop"
  }

  func stop(_ consumer: ResourceConsumer) {
    if let app = app(consumer)?.app {
      Task {
        await memory.quit(app)
        processes.refresh()
      }
    } else {
      processes.signal(.init(consumer: consumer, signal: .quit))
    }
  }

  /// Stops every consumer, waits for them to finish, then reports how many closed and what memory came back.
  func stopAll(_ consumers: [ResourceConsumer]) {
    let apps = consumers.compactMap { app($0)?.app }
    let before = ResourceReading.now()
    for consumer in consumers where consumer.canSignal {
      processes.signal(.init(consumer: consumer, signal: .quit))
    }
    let processes = processes
    Task {
      for app in apps { await memory.quit(app) }
      for _ in 0..<60 where consumers.contains(where: { processes.actingConsumers.contains($0.id) })
      {
        try? await Task.sleep(for: .milliseconds(250))
      }
      let after = await ResourceReading.settled()
      processes.refresh()
      let running = Set(
        consumers.flatMap(\.processIDs).filter { kill($0, 0) == 0 || errno == EPERM })
      let closed = consumers.filter { $0.processIDs.allSatisfy { !running.contains($0) } }.count
      processes.report(
        "Closed \(closed) of \(consumers.count). "
          + MeasuredResult.memory(.init(before: before, after: after)))
    }
  }

  func isBusy(_ consumer: ResourceConsumer) -> Bool {
    if let id = consumer.threadID { return processes.stoppingThreads.contains(id) }
    if let app = app(consumer)?.app { return memory.isActing(on: app) }
    return processes.actingConsumers.contains(consumer.id)
  }
}

enum CPUText {
  static func percent(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(value < 10 ? 1 : 0))) + "%"
  }

  /// Without a fraction, for list columns.
  static func whole(_ value: Double) -> String { "\(Int(value.rounded()))%" }

  static func cores(_ value: Double) -> String {
    (value / 100).formatted(.number.precision(.fractionLength(1))) + " cores"
  }
}
