import SwiftUI

/// The Mac as a whole: what to fix first, then how memory and CPU have been used.
struct MacDetail: View {
  let problems: [MacProblem]
  let message: String?
  @ObservedObject var monitor: SystemMonitor
  @ObservedObject var memory: MemoryRescueModel
  @ObservedObject var processes: DevProcessModel
  @ObservedObject var drive: DriveBreakdownModel
  let perform: (MacFix) -> Void
  @AppStorage("history.memorySeconds") private var seconds = 86_400.0

  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      BlitzDetailHeader(title: "This Mac", status: status, tone: .muted) { MacIcon(size: 48) }
      if !problems.isEmpty {
        VStack(alignment: .leading, spacing: 20) {
          ForEach(problems) { problem in
            row(problem, isFirst: problem.id == firstFix)
          }
        }
      }
      if let message { BlitzStatusLine(text: message, tone: .working) }
      PausedBuildsSection(processes: processes)
      memorySection
      cpuSection
      HistoryRangePicker(seconds: $seconds)
      pressureSection
      if let error = monitor.historyPersistenceError {
        BlitzStatusLine(text: error, tone: .warning)
      }
    }
  }

  private var status: String? {
    problems.isEmpty ? "Nothing to fix" : nil
  }

  // MARK: Problems

  /// The one highlighted button: the first problem whose button does more than dismiss it.
  private var firstFix: String? { problems.first { $0.id != "restart" }?.id }

  private func row(_ problem: MacProblem, isFirst: Bool) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      VStack(alignment: .leading, spacing: 3) {
        Text(problem.title).font(BlitzType.section).fixedSize(horizontal: false, vertical: true)
        BlitzDetailNote(problem.detail)
      }
      if problem.id == "disk", let removal = drive.removal {
        removalProgress(removal)
      } else {
        BlitzDetailButton(title: problem.fixTitle, emphasis: isFirst ? .accent : .secondary) {
          perform(problem.fix)
        }.disabled(drive.busyID != nil)
      }
      ForEach(problem.more, id: \.title) { link in
        Button(link.title) { perform(link.fix) }.buttonStyle(.plain).font(BlitzType.body)
          .foregroundStyle(BlitzUI.supportingText).underline().multilineTextAlignment(.leading)
          .blitzPointingHand()
      }
    }
  }

  /// Deleting an iOS version can take a minute, so each step and the space it gave back show here.
  private func removalProgress(_ removal: DriveRemovalProgress) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      BlitzProgressBar(
        fraction: (Double(removal.done) + 0.5) / Double(max(1, removal.total)), height: 4)
      Text("Deleting \(removal.current), \(removal.done + 1) of \(removal.total)")
        .font(BlitzType.body).lineLimit(1).truncationMode(.middle)
      Text("\(ByteText.compact(removal.freed)) freed").font(BlitzType.body).monospacedDigit()
        .foregroundStyle(BlitzUI.secondaryText)
    }
  }

  // MARK: Readings

  private var memorySection: some View {
    let snapshot = monitor.snapshot
    let tone = processes.pressure.risk.tone
    return VStack(alignment: .leading, spacing: 10) {
      reading(
        "Memory",
        "\(ByteText.compact(snapshot.ramUsed)) of \(ByteText.compact(snapshot.ramTotal))")
      ResourcePlot(
        samples: monitor.resourceSamples, kind: .memory, color: tone.meterColor, seconds: seconds
      ).frame(height: 84)
      BlitzFacts([
        ("Free", ByteText.compact(snapshot.ramAvailable)),
        ("Compressed", memory.sample.map { ByteText.compact($0.compressed) }),
        ("Moved to disk", memory.sample?.swapUsed.map(ByteText.compact)),
      ])
      leaders(.memory)
    }
  }

  private var cpuSection: some View {
    let snapshot = monitor.snapshot
    let usage = snapshot.cpuUsage
    return VStack(alignment: .leading, spacing: 10) {
      reading("CPU", usage.map(PercentText.make) ?? "")
      ResourcePlot(
        samples: monitor.resourceSamples, kind: .cpu,
        color: (usage.map(MenuBarTones.cpu) ?? .muted).meterColor, seconds: seconds
      ).frame(height: 84)
      if snapshot.thermalStatus != .nominal {
        BlitzStatusLine(
          text: "This Mac is hot, so macOS slows the CPU until it cools.", tone: .warning)
      }
      leaders(.cpu)
    }
  }

  private func reading(_ title: String, _ value: String) -> some View {
    HStack {
      Text(title).font(BlitzType.section).accessibilityAddTraits(.isHeader)
      Spacer()
      Text(value).font(BlitzType.callout).monospacedDigit().foregroundStyle(BlitzUI.supportingText)
    }
  }

  /// The apps behind the peaks in the chart above.
  @ViewBuilder private func leaders(_ kind: ResourceKind) -> some View {
    let top = ResourceLeaders.rank(
      .init(samples: monitor.resourceSamples, kind: kind, seconds: seconds)
    ).prefix(3)
    if !top.isEmpty {
      VStack(alignment: .leading, spacing: 9) {
        Text("Highest use").font(BlitzType.body).foregroundStyle(BlitzUI.secondaryText)
        ForEach(top) { leader in
          HStack(spacing: 8) {
            ApplicationIcon(source: .name(leader.name), size: 16, fallback: "terminal")
            Text(leader.name).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            Text(
              kind == .cpu
                ? CPUText.whole(leader.peak) : ByteText.compact(UInt64(max(0, leader.peak)))
            ).monospacedDigit().foregroundStyle(BlitzUI.secondaryText)
          }.font(BlitzType.callout)
            .help("Highest at \(leader.peakAt.formatted(date: .abbreviated, time: .shortened))")
        }
      }.padding(.top, 4)
    }
  }

  @ViewBuilder private var pressureSection: some View {
    let since = Date.now.addingTimeInterval(-86_400)
    let events = Array(
      memory.incidents.filter { $0.kind == "pressure" && $0.date > since }.prefix(8))
    if !events.isEmpty {
      VStack(alignment: .leading, spacing: 10) {
        Text("Memory ran short today").font(BlitzType.section)
        ForEach(events) { event in
          VStack(alignment: .leading, spacing: 2) {
            HStack {
              Text(event.displayTitle)
              Spacer()
              Text(event.date, format: .dateTime.hour().minute()).monospacedDigit()
                .foregroundStyle(BlitzUI.secondaryText)
            }.font(BlitzType.callout)
            if !event.apps.isEmpty {
              BlitzDetailNote(
                event.apps.prefix(3).map { "\($0.name) \(ByteText.compact($0.bytes))" }
                  .joined(separator: ", "))
            }
          }
        }
      }
    }
  }
}

extension MemoryRisk {
  /// Rising memory is reported in gray; amber and red start at warning.
  var tone: BlitzStatusTone {
    switch self {
    case .normal: .good
    case .growing: .working
    case .warning: .warning
    case .critical: .critical
    }
  }
}
