import AppKit
import SwiftUI

struct MemoryGuardControls: View {
  @ObservedObject var model: MemoryRescueModel
  @AppStorage(BuildBrakePolicy.key) private var buildBrake = true
  @AppStorage(BuildBrakePolicy.backgroundKey) private var backgroundBuilds = true

  var body: some View {
    let anyAlert = model.alertsEnabled || model.diskAlertsEnabled
    SettingsGroup("Alerts") {
      Toggle(
        "Warn when memory runs low",
        isOn: Binding(get: { model.alertsEnabled }, set: { model.setAlertsEnabled($0) }))
      Toggle(
        "Warn when less than \(DiskSpacePolicy.reserveLabel) of storage is free",
        isOn: Binding(get: { model.diskAlertsEnabled }, set: { model.setDiskAlertsEnabled($0) }))
      if anyAlert {
        Text(model.notificationStatus).font(BlitzType.body).foregroundStyle(BlitzUI.secondaryText)
        HStack {
          Button("Send test alert") { Task { await model.testNotification() } }
          Button("Open notification settings…") { SystemSettingsPane.notifications.open() }
        }.blitzButton(.secondary).padding(.top, 8)
      }
    }
    SettingsGroup("Builds") {
      SettingsToggle(
        title: "Run builds in the background",
        note: "Apps stay responsive while type checks and compilers run. Builds take longer.",
        isOn: $backgroundBuilds)
      SettingsToggle(
        title: "Pause builds before memory runs out",
        note: "Only those using more than 1 GB. They continue on their own.", isOn: $buildBrake)
    }
  }
}

extension MemoryPressureLevel {
  var tone: BlitzStatusTone {
    switch self {
    case .normal: .good
    case .warning: .warning
    case .critical: .critical
    case .unknown: .muted
    }
  }
}
