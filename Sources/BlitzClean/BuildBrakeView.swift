import SwiftUI

/// Builds BlitzClean paused to keep memory from running out, each with Resume and Stop.
struct PausedBuildsSection: View {
  @ObservedObject var processes: DevProcessModel

  var body: some View {
    let entries = processes.brakePaused.sorted { $0.process.footprint > $1.process.footprint }
    if !entries.isEmpty {
      VStack(alignment: .leading, spacing: 14) {
        Text("Paused builds").font(BlitzType.section)
        ForEach(entries, id: \.process.identity.process.processID) { row($0) }
      }
    }
  }

  private func isStuck(_ entry: BuildBrakeEntry) -> Bool {
    Date.now.timeIntervalSince(entry.pausedAt) >= BuildBrakePolicy.stuckAfter
      && processes.pressure.risk >= .warning
  }

  private func row(_ entry: BuildBrakeEntry) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      BlitzFacts([(entry.process.label, ByteText.compact(entry.process.footprint))])
      BlitzDetailNote(
        isStuck(entry)
          ? "Memory is still too short to resume it. Stopping frees its memory."
          : "Resumes on its own when memory frees up.")
      HStack(spacing: 8) {
        BlitzDetailButton(title: "Resume") {
          processes.releaseBrake(.init(entry: entry, stop: false))
        }
        BlitzDetailButton(title: "Stop") {
          processes.releaseBrake(.init(entry: entry, stop: true))
        }
      }
    }
  }
}
