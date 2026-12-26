import SwiftUI

/// One resource in the menu bar panel: its value, how full it is and the page that explains it.
struct MacVital: Identifiable, Equatable {
  struct Input {
    let snapshot: SystemSnapshot
    let memoryDisplay: MenuBarMemoryDisplay
    let memoryTone: BlitzStatusTone
  }

  let page: CleanPage
  let title: String
  let value: String
  /// Share in use, from 0 to 1; absent while the reading is unavailable.
  let load: Double?
  let tone: BlitzStatusTone

  var id: String { title }

  static func all(_ input: Input) -> [MacVital] {
    let snapshot = input.snapshot
    let hasRAM = snapshot.ramTotal > 0
    let hasDisk = snapshot.diskTotal > 0
    let memory =
      input.memoryDisplay.value(snapshot) + (input.memoryDisplay == .available ? " free" : " used")
    return [
      .init(
        page: .apps, title: "Memory", value: hasRAM ? memory : "—",
        load: hasRAM ? snapshot.ramUsedRatio : nil, tone: input.memoryTone),
      .init(
        page: .apps, title: "CPU", value: snapshot.cpuUsage.map(PercentText.make) ?? "—",
        load: snapshot.cpuUsage, tone: snapshot.cpuUsage.map(MenuBarTones.cpu) ?? .muted),
      .init(
        page: .storage, title: "Storage",
        value: hasDisk ? "\(ByteText.compact(snapshot.diskAvailable)) free" : "—",
        load: hasDisk ? snapshot.diskUsedRatio : nil, tone: MenuBarTones.disk(snapshot)),
    ]
  }
}
