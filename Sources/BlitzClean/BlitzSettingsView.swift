import SwiftUI

/// Settings, in plain groups. Every choice is one line; a second line explains only what its name cannot.
struct BlitzSettingsView: View {
  @ObservedObject var memory: MemoryRescueModel
  @ObservedObject var launchAtLogin: LaunchAtLoginController
  @ObservedObject var storage: StorageBreakdownModel
  @ObservedObject var recovery: AppRecoveryModel
  @ObservedObject var permissions: PermissionsModel
  @ObservedObject var updates: AppUpdateController
  @State private var roots = DeveloperLocations.additionalProjectRoots

  var body: some View {
    VStack(spacing: 0) {
      BlitzPageHeader(title: "Settings") {}
      ScrollView {
        VStack(alignment: .leading, spacing: 32) {
          PermissionSetupSection(memory: memory, recovery: recovery, permissions: permissions)
          SettingsGroup("General") {
            Toggle(
              "Open at login",
              isOn: Binding(
                get: { launchAtLogin.enabled }, set: { launchAtLogin.setEnabled($0) }))
            if updates.isAvailable {
              Toggle(
                "Check for updates automatically",
                isOn: Binding(
                  get: { updates.automaticChecks }, set: { updates.setAutomaticChecks($0) }))
            }
          }
          SettingsGroup(
            "Menu bar",
            note: "To quit completely, choose Quit BlitzClean from the menu bar panel."
          ) { MenuBarDisplayControls() }
          MemoryGuardControls(model: memory)
          projectFolders
          about
        }
        .font(BlitzType.callout).toggleStyle(BlitzSwitchStyle())
        .frame(maxWidth: 560, alignment: .leading)
        .padding(.horizontal, BlitzUI.pagePadding).padding(.top, 8).padding(.bottom, 32)
        .frame(maxWidth: .infinity, alignment: .topLeading)
      }
    }
  }

  private var projectFolders: some View {
    SettingsGroup(
      "Project folders", note: "Your home folder is always included. Add projects kept elsewhere."
    ) {
      ForEach(roots, id: \.self) { root in
        HStack {
          Text(HomePath.short(root)).lineLimit(1).truncationMode(.middle).help(root)
          Spacer()
          Button("Remove") { setRoots(roots.filter { $0 != root }) }
            .blitzButton(.quiet).controlSize(.small)
        }.frame(minHeight: 34)
      }
      Button("Add folder…") { addRoot() }.blitzButton(.secondary).padding(.top, 4)
    }
  }

  private var about: some View {
    SettingsGroup("About") {
      HStack(spacing: 8) {
        VStack(alignment: .leading, spacing: 2) {
          Text("BlitzClean \(AppBrand.version)")
          Text(updates.detail).font(BlitzType.body).foregroundStyle(BlitzUI.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer()
        if updates.status == .checking || updates.isWaitingForUpdater {
          ProgressView().controlSize(.small)
        }
        Button(updates.actionTitle) { updates.check() }
          .blitzButton(updates.version == nil ? .secondary : .accent)
          .disabled(!updates.canCheck)
      }.frame(minHeight: 44)
      HStack(spacing: 16) {
        Link("Source code", destination: AppBrand.repositoryURL)
        ForEach(AppBrand.family) { app in Link(app.name, destination: app.url) }
      }.buttonStyle(.plain).font(BlitzType.body).underline()
        .foregroundStyle(BlitzUI.supportingText).padding(.top, 4)
    }
  }

  private func addRoot() {
    guard let path = Finder.chooseFolder(), !roots.contains(path) else { return }
    setRoots(roots + [path])
  }

  private func setRoots(_ value: [String]) {
    roots = value
    UserDefaults.standard.set(value, forKey: "locations.projectRoots")
    storage.scanCleanup()
  }
}

struct SettingsGroup<Content: View>: View {
  let title: String
  let note: String?
  @ViewBuilder let content: () -> Content

  init(_ title: String, note: String? = nil, @ViewBuilder content: @escaping () -> Content) {
    self.title = title
    self.note = note
    self.content = content
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title).font(BlitzType.headline).accessibilityAddTraits(.isHeader)
        .padding(.bottom, note == nil ? 6 : 2)
      if let note {
        Text(note).font(BlitzType.body).foregroundStyle(BlitzUI.secondaryText)
          .fixedSize(horizontal: false, vertical: true).padding(.bottom, 6)
      }
      content()
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// A switch with a second line saying what turning it on does.
struct SettingsToggle: View {
  let title: String
  let note: String
  @Binding var isOn: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Toggle(title, isOn: $isOn)
      Text(note).font(BlitzType.body).foregroundStyle(BlitzUI.secondaryText)
        .fixedSize(horizontal: false, vertical: true).padding(.trailing, 60).padding(.bottom, 6)
    }
  }
}
