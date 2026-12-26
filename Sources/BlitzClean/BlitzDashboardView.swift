import AppKit
import SwiftUI

enum CleanPage: String, CaseIterable, Identifiable {
  case apps = "Apps"
  case projects = "Projects"
  case storage = "Storage"
  case settings = "Settings"
  var id: Self { self }
  var symbol: String {
    switch self {
    case .apps: "square.grid.2x2"
    case .projects: "folder"
    case .storage: "internaldrive"
    case .settings: "gearshape"
    }
  }

  static let main: [Self] = [.apps, .projects, .storage]

  static func destination(for window: String) -> Self? {
    switch window {
    case "workspace": .projects
    case "storage-breakdown": .storage
    case "memory-rescue", "processes", "app-recovery": .apps
    default: nil
    }
  }

  /// Pages from earlier versions open where their feature lives now.
  static func restored(_ value: String?) -> Self {
    switch value {
    case "Worktrees", "Developer storage": .storage
    case "Project folders": .settings
    default: value.flatMap(Self.init(rawValue:)) ?? .apps
    }
  }
}

enum CleanStoragePage: String, CaseIterable {
  case drive = "Drives"
  case browse = "Browse"
  case cleanup = "Cleanup"

  var title: String {
    switch self {
    case .drive: "Usage"
    case .browse: "Browse"
    case .cleanup: "Clean up"
    }
  }

  static func restored(_ value: String?) -> Self {
    switch value {
    case "Drive", "Mac", "Inventory": .drive
    case "Caches", "Dependencies": .cleanup
    case "Files & media", "Files": .browse
    default: value.flatMap(Self.init(rawValue:)) ?? .drive
    }
  }
}

@MainActor
extension OpenWindowAction {
  @MainActor func dashboard() {
    NSApp.setActivationPolicy(.regular)
    callAsFunction(id: "dashboard")
    NSApp.activate(ignoringOtherApps: true)
  }
}

final class CleanNavigation: ObservableObject {
  private let defaults: UserDefaults
  @Published var page: CleanPage {
    didSet { defaults.set(page.rawValue, forKey: "navigation.page") }
  }
  @Published var storagePage: CleanStoragePage {
    didSet { defaults.set(storagePage.rawValue, forKey: "navigation.storagePage") }
  }

  @Published var driveDestination: DriveDestination?
  /// The selected row on Apps; nil shows this Mac.
  @Published var selectedApp: String?

  func openDrive(_ destination: DriveDestination) {
    driveDestination = destination
    storagePage = destination.action == .breakdown ? .drive : .browse
    page = .storage
  }

  init(_ defaults: UserDefaults = .standard) {
    self.defaults = defaults
    let savedPage = defaults.string(forKey: "navigation.page")
    page = CleanPage.restored(savedPage)
    storagePage =
      savedPage == "Developer storage" || savedPage == "Worktrees"
      ? .cleanup : CleanStoragePage.restored(defaults.string(forKey: "navigation.storagePage"))
    defaults.set(page.rawValue, forKey: "navigation.page")
    defaults.set(storagePage.rawValue, forKey: "navigation.storagePage")
  }

  /// Opens the page that resolves the limiting resource.
  func review(_ pressure: PressureAssessment) {
    if pressure.limit == .disk {
      storagePage = .drive
      page = .storage
    } else {
      page = .projects
    }
  }
}

struct DashboardServices {
  let recovery: AppRecoveryModel
  let permissions: PermissionsModel
  let docker: DockerStorageModel
  let folders: FolderExplorerModel
  let launchAtLogin: LaunchAtLoginController
  let updates: AppUpdateController
  let restarts: RestartReportModel
}

struct BlitzDashboardView: View {
  @ObservedObject var monitor: SystemMonitor
  @ObservedObject var memory: MemoryRescueModel
  @ObservedObject var cleanup: QuickCleanModel
  @ObservedObject var storage: StorageBreakdownModel
  @ObservedObject var navigation: CleanNavigation
  @ObservedObject var developerBrowser: DeveloperBrowserModel
  @ObservedObject var processes: DevProcessModel
  @ObservedObject var workspaces: WorkspaceController
  let services: DashboardServices

  var body: some View {
    HStack(spacing: 0) {
      BlitzSidebar(
        navigation: navigation, recovery: services.recovery, memory: memory,
        permissions: services.permissions, monitor: monitor, processes: processes)
      Rectangle().fill(BlitzUI.separator).frame(width: 1)
      pageContent
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BlitzUI.canvasBackground)
    }
    .ignoresSafeArea(.container, edges: .top)
    .toolbar(removing: .sidebarToggle)
    .navigationTitle(AppBrand.name)
    .blitzTheme()
    .frame(minWidth: 980, minHeight: 640)
    .blitzDropdownHost()
    .task {
      monitor.refresh()
      memory.refresh()
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    {
      _ in
      services.permissions.refresh()
      services.recovery.refreshPermission()
      Task { await memory.configureNotifications(requestPermission: false) }
    }
  }

  @ViewBuilder private var pageContent: some View {
    switch navigation.page {
    case .apps:
      AppsPage(
        models: .init(
          monitor: monitor, memory: memory, processes: processes, recovery: services.recovery,
          storage: storage, restarts: services.restarts),
        navigation: navigation)
    case .projects:
      WorkspaceProjectsView(processes: processes, controller: workspaces, monitor: monitor)
    case .storage:
      StoragePage(
        cleanup: cleanup, storage: storage, navigation: navigation,
        docker: services.docker, folders: services.folders, monitor: monitor,
        worktrees: .init(model: developerBrowser, processes: processes, workspaces: workspaces))
    case .settings:
      BlitzSettingsView(
        memory: memory, launchAtLogin: services.launchAtLogin, storage: storage,
        recovery: services.recovery, permissions: services.permissions, updates: services.updates)
    }
  }
}

private struct BlitzSidebar: View {
  @ObservedObject var navigation: CleanNavigation
  @ObservedObject var recovery: AppRecoveryModel
  @ObservedObject var memory: MemoryRescueModel
  @ObservedObject var permissions: PermissionsModel
  @ObservedObject var monitor: SystemMonitor
  @ObservedObject var processes: DevProcessModel
  @AppStorage(PermissionSkips.key) private var skippedPermissions = ""

  private var values: [CleanPage: SidebarValue] {
    SidebarValue.all(
      .init(
        snapshot: monitor.snapshot, frozenApps: recovery.attentionCount,
        agents: processes.threads.count, missingPermissions: missingPermissions))
  }

  private var missingPermissions: Int {
    PermissionState(
      notifications: memory.notificationsAllowed, accessibility: recovery.accessibilityEnabled,
      fullDiskAccess: permissions.fullDiskAccess,
      skipped: PermissionSkips.decode(skippedPermissions)
    ).missingCount
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Color.clear.frame(height: BlitzUI.toolbarHeight).contentShape(Rectangle())
        .blitzWindowDrag()
      let values = values
      ForEach(Array(CleanPage.main.enumerated()), id: \.element) { index, page in
        item(page, value: values[page])
          .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
      }
      Spacer(minLength: 16)
      item(.settings, value: values[.settings])
        .keyboardShortcut(",", modifiers: .command)
    }
    .padding(.horizontal, 8)
    .padding(.bottom, 8)
    .frame(width: BlitzUI.sidebarWidth)
    .frame(maxHeight: .infinity, alignment: .top)
    .background(BlitzUI.sidebarBackground)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Pages")
  }

  private func item(_ page: CleanPage, value: SidebarValue?) -> some View {
    let selected = navigation.page == page
    return Button {
      navigation.page = page
    } label: {
      HStack(spacing: 8) {
        Image(systemName: page.symbol).font(.system(size: 14)).frame(width: 20)
          .foregroundStyle(selected ? BlitzUI.primaryText : BlitzUI.secondaryText)
        Text(page.rawValue).font(BlitzType.callout).foregroundStyle(BlitzUI.primaryText)
        Spacer(minLength: 4)
        if let value {
          Text(value.text).font(BlitzType.body).monospacedDigit()
            .foregroundStyle(
              value.tone == .warning || value.tone == .critical
                ? value.tone.color : BlitzUI.secondaryText)
        }
      }
      .lineLimit(1).padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 32)
      .contentShape(Rectangle())
    }
    .buttonStyle(BlitzSelectionButtonStyle(isSelected: selected))
    .accessibilityValue(value?.text ?? "")
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
