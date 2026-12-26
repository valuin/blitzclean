import AppKit
import SwiftUI

struct BlitzTrayView: View {
  @ObservedObject var monitor: SystemMonitor
  @ObservedObject var memory: MemoryRescueModel
  @ObservedObject var recovery: AppRecoveryModel
  @ObservedObject var navigation: CleanNavigation
  @ObservedObject var updates: AppUpdateController
  @ObservedObject var processes: DevProcessModel
  @Environment(\.openWindow) private var openWindow
  @AppStorage(MenuBarPreferenceKey.memoryDisplay) private var memoryDisplay = MenuBarMemoryDisplay
    .available

  private var snapshot: SystemSnapshot { monitor.snapshot }
  private var commands: ConsumerCommands { .init(processes: processes, memory: memory) }

  private var vitals: [MacVital] {
    MacVital.all(
      .init(snapshot: snapshot, memoryDisplay: memoryDisplay, memoryTone: memory.pressure.tone))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      header
      VStack(spacing: 0) { ForEach(vitals) { vitalRow($0) } }.padding(.horizontal, 8)
      if let problem {
        separator
        problemView(problem)
      }
      topConsumers
      TrayDrivesView { destination in
        navigation.openDrive(destination)
        openWindow.dashboard()
      }
      separator
      footer
    }
    .frame(width: 320)
    .background(BlitzUI.canvasBackground)
    .blitzTheme().blitzDropdownHost()
  }

  private var separator: some View {
    Rectangle().fill(BlitzUI.separator).frame(height: 1).padding(.vertical, 8)
  }

  private var header: some View {
    HStack(spacing: 8) {
      Text(AppBrand.name).font(BlitzType.section)
      Spacer()
      if updates.version != nil {
        Button(updates.actionTitle) { updates.check() }
          .blitzButton(.secondary).controlSize(.small).fixedSize().help(updates.detail)
      }
      BlitzActionMenu(label: "More") {
        Button("Settings…") { open(.settings) }
        if updates.version == nil {
          Button("Check for updates…") { updates.check() }.disabled(!updates.canCheck)
        }
        Button("Emergency controls (⌃⌥⌘R)") { EmergencyControlsLauncher.open() }
        Divider()
        Button("Quit BlitzClean") { AppLifetime.stopMonitoringAndQuit() }
      }
    }.padding(.leading, 20).padding(.trailing, 10).padding(.top, 8).padding(.bottom, 2)
  }

  // MARK: Memory, CPU and storage

  private func vitalRow(_ vital: MacVital) -> some View {
    let alert = vital.tone == .warning || vital.tone == .critical
    return Button {
      if vital.page == .apps { navigation.selectedApp = nil }
      open(vital.page)
    } label: {
      VStack(spacing: 6) {
        HStack {
          Text(vital.title).foregroundStyle(BlitzUI.primaryText)
          Spacer()
          Text(vital.value).monospacedDigit()
            .foregroundStyle(alert ? vital.tone.color : BlitzUI.secondaryText)
        }.font(BlitzType.callout)
        BlitzMeter(fraction: vital.load ?? 0, tone: alert ? vital.tone : .muted, height: 4)
      }
      .padding(.horizontal, 12).padding(.vertical, 8).contentShape(Rectangle())
    }
    .buttonStyle(BlitzRowButtonStyle(radius: 5))
    .accessibilityLabel("\(vital.title), \(vital.value)")
  }

  // MARK: Problem

  /// The worst thing right now and the one action that helps; nothing when all is well.
  private struct Problem {
    let title: String
    let detail: String?
    let tone: BlitzStatusTone
    let actionTitle: String
    let perform: () -> Void
  }

  private var problem: Problem? {
    let commands = commands
    if recovery.attentionCount > 0 {
      return Problem(
        title: recovery.attentionCount == 1
          ? "1 app is frozen" : "\(recovery.attentionCount) apps are frozen",
        detail: nil, tone: .warning, actionTitle: "Show", perform: { open(.apps) })
    }
    let capacity = memory.capacity
    if capacity.limit == .disk, capacity.risk > .normal {
      return Problem(
        title: capacity.title, detail: "Free up space before large downloads or builds.",
        tone: capacity.risk.tone, actionTitle: "Free up space",
        perform: {
          navigation.storagePage = .cleanup
          open(.storage)
        })
    }
    if let busy = processes.consumers.filter({
      $0.canSignal && !$0.isPaused
        && processes.activity.busy(.init(id: $0.id, now: .now)) >= ConsumerActivity.runawayAfter
    }).max(by: { $0.cpuPercent < $1.cpuPercent }) {
      return Problem(
        title: "\(busy.name) is using a lot of CPU",
        detail: "\(CPUText.cores(busy.cpuPercent)) for a while", tone: .warning,
        actionTitle: "Pause",
        perform: { processes.signal(.init(consumer: busy, signal: .pause)) })
    }
    let idle = FreeMemoryPlan.idle(
      .init(
        consumers: processes.consumers, activity: processes.activity,
        quittableApps: commands.quittableApps, now: .now))
    let short = capacity.risk >= .warning && capacity.limit == .memory
    let target =
      idle.first
      ?? (short ? processes.consumers.first { commands.canStop($0) && !$0.isPaused } : nil)
    if let target {
      let idleFor = processes.activity.idle(.init(id: target.id, now: .now))
      let frees = "frees \(ByteText.compact(target.memoryBytes))"
      return Problem(
        title: short
          ? capacity.title : "\(target.name) has been idle for \(DurationText.short(idleFor))",
        detail: "Closing \(short ? target.name : "it") \(frees).",
        tone: short ? capacity.risk.tone : .muted, actionTitle: commands.stopTitle(target),
        perform: { commands.stop(target) })
    }
    return capacity.risk > .normal
      ? Problem(
        title: capacity.title, detail: "Quit what you are not using.", tone: capacity.risk.tone,
        actionTitle: "Show apps", perform: { open(.apps) }) : nil
  }

  private func problemView(_ problem: Problem) -> some View {
    HStack(alignment: .center, spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(problem.title).font(BlitzType.rowTitle)
          .foregroundStyle(problem.tone == .muted ? BlitzUI.primaryText : problem.tone.color)
        if let detail = problem.detail {
          Text(detail).font(BlitzType.body).foregroundStyle(BlitzUI.secondaryText)
        }
      }.fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      Button(problem.actionTitle, action: problem.perform).blitzButton(.accent).fixedSize()
    }.padding(.horizontal, 20).padding(.vertical, 4)
  }

  // MARK: Top consumers

  @ViewBuilder private var topConsumers: some View {
    let top = Array(processes.consumers.filter { $0.kind != .system }.prefix(3))
    if !top.isEmpty {
      separator
      VStack(alignment: .leading, spacing: 2) {
        BlitzGroupLabel(title: "Using the most memory").padding(.horizontal, 12)
          .padding(.bottom, 2)
        ForEach(top) { consumer in
          TrayConsumerRow(
            consumer: consumer, commands: commands,
            onOpen: {
              navigation.selectedApp = consumer.id
              open(.apps)
            })
        }
      }.padding(.horizontal, 8)
    }
  }

  private var footer: some View {
    Button {
      openWindow.dashboard()
    } label: {
      Text("Open BlitzClean").frame(maxWidth: .infinity)
    }.blitzButton(.secondary).controlSize(.large).padding(.horizontal, 12).padding(.bottom, 12)
  }

  private func open(_ page: CleanPage) {
    navigation.page = page
    openWindow.dashboard()
  }
}

/// A memory user in the panel; its Stop or Quit button replaces the value on hover.
private struct TrayConsumerRow: View {
  let consumer: ResourceConsumer
  let commands: ConsumerCommands
  let onOpen: () -> Void
  @State private var hovered = false

  var body: some View {
    HStack(spacing: 10) {
      Button(action: onOpen) {
        HStack(spacing: 10) {
          if consumer.kind == .workload, let directory = consumer.directory {
            ProjectIcon(directory: directory, processName: "", size: 20, fallbackSymbol: "terminal")
          } else {
            ApplicationIcon(source: .name(consumer.iconName), size: 20, fallback: "terminal")
          }
          Text(consumer.name).foregroundStyle(BlitzUI.primaryText).lineLimit(1)
            .truncationMode(.middle)
          Spacer(minLength: 8)
          if !hovered || !commands.canStop(consumer) {
            Text(ByteText.full(consumer.memoryBytes)).monospacedDigit()
              .foregroundStyle(BlitzUI.secondaryText)
          }
        }.font(BlitzType.callout).contentShape(Rectangle())
      }.buttonStyle(.plain)
      if hovered, commands.canStop(consumer) {
        Button(commands.stopTitle(consumer)) { commands.stop(consumer) }
          .blitzButton(.secondary).controlSize(.mini)
          .disabled(commands.isBusy(consumer))
      }
    }
    .padding(.horizontal, 12).frame(height: 34)
    .background(
      hovered ? BlitzUI.hoverFill : .clear, in: RoundedRectangle(cornerRadius: 5)
    )
    .onHover { hovered = $0 }
  }
}
