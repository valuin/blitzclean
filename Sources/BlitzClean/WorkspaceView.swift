import AppKit
import SwiftUI

/// Repositories, AI agents and other folders with something running, and what each is doing.
struct WorkspaceProjectsView: View {
  @ObservedObject var processes: DevProcessModel
  @ObservedObject var controller: WorkspaceController
  @ObservedObject var monitor: SystemMonitor
  @StateObject var repos = RepoWorkspaceModel()
  @StateObject var docker = DockerProjectsModel()
  @State var selection = ""
  @State var editing: WorkspacePreference?
  @State var pending: PendingProcessAction?
  @State private var query = ""

  enum Item: Identifiable {
    case agents
    case repo(RepoGroup)
    case worktree(RepoWorktree, RepoGroup)
    case project(WorkspaceProject)
    case leftover(LeftoverProcess)

    var id: String {
      switch self {
      case .agents: "agents"
      case .repo(let group): "repo:" + group.id
      case .worktree(let worktree, _): "worktree:" + worktree.path
      case .project(let project): "project:" + project.directory
      case .leftover(let process): "leftover:" + process.id
      }
    }

    /// A repository with one worktree in use is one row; two rows would repeat the same numbers.
    static func rows(_ group: RepoGroup) -> [Item] {
      let worktrees: [Item] = group.active.map { .worktree($0, group) }
      return worktrees.count == 1 ? worktrees : [.repo(group)] + worktrees
    }
  }

  private struct Listing {
    var agents = false
    var repos: [RepoGroup] = []
    var others: [WorkspaceProject] = []
    var leftovers: [LeftoverProcess] = []
    var stopped: [WorkspaceProject] = []

    var items: [Item] {
      (agents ? [.agents] : [])
        + repos.flatMap(Item.rows) + others.map(Item.project) + leftovers.map(Item.leftover)
        + stopped.map(Item.project)
    }
  }

  var body: some View {
    let listing = listing
    let items = listing.items
    let selected = items.first { $0.id == selection } ?? items.first
    BlitzListDetail {
      VStack(spacing: 0) {
        BlitzPageHeader(title: "Projects") {
          BlitzSearchField(title: "Search", text: $query).frame(minWidth: 90, maxWidth: 200)
          Button("Add project…") { chooseProject() }.blitzButton(.secondary)
        }
        columnTitles
        ScrollView {
          LazyVStack(spacing: 0) {
            rows(listing, selected: selected?.id)
            if items.isEmpty { empty }
          }.padding(.horizontal, 8).padding(.bottom, 12)
        }
        .blitzArrowKeys(items.map(\.id), selected: selected?.id ?? "") { select($0) }
      }
    } detail: {
      VStack(alignment: .leading, spacing: 18) {
        if let editing {
          WorkspaceEditor(
            preference: editing, controller: controller, onClose: { self.editing = nil }
          ).id(editing.id)
        } else if let selected {
          detail(selected)
        }
        if let message = processes.projectAction ?? controller.status ?? processes.statusMessage
          ?? repos.message ?? docker.message
        {
          BlitzStatusLine(text: message, tone: .working)
        }
      }
    }
    .blitzConfirmation($pending)
    .task {
      while !Task.isCancelled {
        docker.refresh()
        try? await Task.sleep(for: .seconds(RefreshCadence.interval(.docker)))
      }
    }
    .onChange(of: controller.preferences) { processes.updateProjectTargets() }
    .onChange(of: processes.scannedAt, initial: true) { readRepositories() }
  }

  private func select(_ id: String) {
    selection = id
    editing = nil
  }

  // MARK: List

  private var listing: Listing {
    let projects = WorkspaceCatalog.includingDocker(
      .init(
        projects: processes.projects(controller.preferences),
        containers: docker.snapshot?.containers ?? [])
    ).filter { project in
      query.isEmpty || project.preference.name.localizedCaseInsensitiveContains(query)
        || project.directory.localizedCaseInsensitiveContains(query)
        || project.servers.flatMap(\.listeningPorts).contains { String($0).contains(query) }
    }
    let grouped = RepoGrouping.group(
      .init(
        projects: projects, agents: processes.threads.filter { $0.matches(query) },
        checkouts: repos.checkouts, worktrees: repos.worktrees))
    return Listing(
      agents: query.isEmpty && !processes.threads.isEmpty, repos: grouped.repos,
      others: grouped.others,
      leftovers: processes.visibleLeftovers.filter { query.isEmpty || $0.matches(query) },
      stopped: projects.filter { !$0.isRunning })
  }

  private enum Columns {
    static let agents: CGFloat = 70
    static let memory: CGFloat = 80
  }

  private var columnTitles: some View {
    HStack(spacing: 10) {
      Text("Name")
      Spacer()
      Text("Agents").frame(width: Columns.agents, alignment: .trailing)
      Text("Memory").frame(width: Columns.memory, alignment: .trailing)
    }.font(BlitzType.body).foregroundStyle(BlitzUI.secondaryText)
      .padding(.horizontal, 20).frame(height: 28)
  }

  @ViewBuilder private func rows(_ listing: Listing, selected: String?) -> some View {
    if listing.agents { row(.agents, selected: selected) }
    ForEach(listing.repos) { group in
      ForEach(Item.rows(group)) { row($0, selected: selected) }
    }
    if !listing.others.isEmpty {
      heading("Other folders")
      ForEach(listing.others) { row(.project($0), selected: selected) }
    }
    if !listing.leftovers.isEmpty || !processes.hiddenLeftoverNames.isEmpty && query.isEmpty {
      heading("Left running by closed apps")
      ForEach(listing.leftovers) { row(.leftover($0), selected: selected) }
      HStack(spacing: 4) {
        if listing.leftovers.count > 1 {
          Button("Quit all \(listing.leftovers.count)…") {
            pending = pendingAction(.quit(listing.leftovers))
          }.disabled(!processes.stoppingLeftovers.isEmpty)
        }
        if !processes.hiddenLeftoverNames.isEmpty {
          Button("Show \(processes.hiddenLeftoverNames.count) hidden") {
            processes.showHiddenLeftovers()
          }
        }
        Spacer()
      }.blitzButton(.quiet).controlSize(.small).padding(.top, 4)
    }
    if !listing.stopped.isEmpty {
      heading("Not running")
      ForEach(listing.stopped) { row(.project($0), selected: selected) }
    }
  }

  private func heading(_ title: String) -> some View {
    BlitzGroupLabel(title: title).frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 12).padding(.top, 20).padding(.bottom, 6)
  }

  @ViewBuilder private var empty: some View {
    if query.isEmpty {
      BlitzEmptyRow(
        text: processes.scannedAt == nil
          ? "Reading what is running…" : "Projects appear here when something runs in them.",
        isLoading: processes.scannedAt == nil)
    } else {
      BlitzEmptyRow(text: "No matches", isLoading: false)
    }
  }

  private func row(_ item: Item, selected: String?) -> some View {
    let values = values(item)
    var indent: CGFloat = 0
    if case .worktree(_, let group) = item, group.active.count > 1 { indent = 24 }
    return BlitzListRow(
      title: title(item), isSelected: item.id == selected, indent: indent,
      select: { select(item.id) }
    ) {
      icon(item, size: 24)
    } trailing: {
      if isPaused(item) { BlitzStatusBadge(title: "Paused", tone: .warning) }
      BlitzColumn(text: values.agents, width: Columns.agents)
      BlitzColumn(text: values.memory, width: Columns.memory)
    }.id(item.id)
  }

  private func values(_ item: Item) -> (agents: String, memory: String) {
    func count(_ value: Int) -> String { value == 0 ? "" : "\(value)" }
    func size(_ bytes: UInt64) -> String { bytes == 0 ? "" : ByteText.full(bytes) }
    switch item {
    case .agents:
      return (
        count(processes.threads.count), size(processes.threads.reduce(0) { $0 + $1.memoryBytes })
      )
    case .repo(let group): return (count(group.agentCount), size(group.memoryBytes))
    case .worktree(let worktree, _):
      return (count(worktree.agents.count), size(worktree.memoryBytes))
    case .project(let project): return ("", size(project.memoryBytes))
    case .leftover(let process): return ("", size(process.memoryBytes ?? 0))
    }
  }

  func title(_ item: Item) -> String {
    switch item {
    case .agents: "All AI agents"
    case .repo(let group): group.name
    case .worktree(let worktree, let group):
      if group.active.count == 1 {
        group.name
      } else if let branch = worktree.checkout?.branch,
        group.active.filter({ $0.checkout?.branch == branch }).count == 1
      {
        branch
      } else {
        PathName.last(worktree.path)
      }
    case .project(let project): project.preference.name
    case .leftover(let process): process.title
    }
  }

  @ViewBuilder func icon(_ item: Item, size: CGFloat) -> some View {
    switch item {
    case .agents: BlitzIconTile(symbol: "terminal", tone: .muted, size: size)
    case .repo(let group):
      ProjectIcon(
        directory: group.primaryPath, processName: "", size: size, fallbackSymbol: "folder.fill")
    case .worktree(_, let group):
      if size > 24 || group.active.count == 1 {
        ProjectIcon(
          directory: group.primaryPath, processName: "", size: size, fallbackSymbol: "folder.fill")
      } else {
        Image(systemName: "arrow.triangle.branch").font(.system(size: 12))
          .foregroundStyle(BlitzUI.secondaryText)
      }
    case .project(let project):
      if project.directory.hasPrefix("docker:") {
        BlitzIconTile(symbol: "shippingbox", tone: .muted, size: size)
      } else {
        ProjectIcon(
          directory: project.directory, processName: "", size: size, fallbackSymbol: "folder.fill")
      }
    case .leftover(let process):
      ProjectIcon(
        directory: process.workingDirectory, processName: process.executableName, size: size,
        fallbackSymbol: "terminal.fill")
    }
  }

  private func isPaused(_ item: Item) -> Bool {
    switch item {
    case .worktree(let worktree, _):
      worktree.project.map { processes.projectTargets[$0.directory]?.isPaused == true } ?? false
    case .project(let project): processes.projectTargets[project.directory]?.isPaused == true
    case .agents, .repo, .leftover: false
    }
  }

  func pendingAction(_ action: LeftoverAction) -> PendingProcessAction {
    let processes = processes
    return .init(
      title: action.title, message: action.message, confirmTitle: action.confirmTitle,
      perform: {
        processes.quitLeftovers(.init(targets: action.processes, force: action.force))
      })
  }

  private func chooseProject() {
    guard let path = Finder.chooseFolder() else { return }
    editing = WorkspacePreference(
      directory: WorkspacePreferences.canonical(path),
      name: PathName.last(path), keepRunning: false, startCommand: nil)
  }

  /// Git state for every running folder and every folder an agent works in.
  func readRepositories() {
    let folders =
      processes.projects(controller.preferences).filter(\.isRunning).map(\.directory)
      + processes.threads.compactMap { $0.directory.flatMap(WorkspaceCatalog.root) }
    repos.update(folders)
  }
}

/// Name and start command of a saved project.
private struct WorkspaceEditor: View {
  @State var preference: WorkspacePreference
  @ObservedObject var controller: WorkspaceController
  let onClose: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text("Project setup").font(BlitzType.title)
      BlitzFacts([("Folder", HomePath.short(preference.directory))])
      VStack(alignment: .leading, spacing: 6) {
        Text("Name").font(BlitzType.callout)
        TextField("Name", text: $preference.name).blitzInput()
      }
      VStack(alignment: .leading, spacing: 6) {
        Text("Start command").font(BlitzType.callout)
        TextField(
          "pnpm dev",
          text: Binding(
            get: { preference.startCommand ?? "" },
            set: { preference.startCommand = $0.isEmpty ? nil : $0 })
        ).blitzInput().font(.system(size: 13, design: .monospaced))
        Text("Runs in this folder when you click Start.").font(BlitzType.body)
          .foregroundStyle(BlitzUI.secondaryText)
      }
      HStack(spacing: 8) {
        Button("Cancel") { onClose() }.keyboardShortcut(.cancelAction).blitzButton(.secondary)
        Button("Save") {
          controller.save(preference)
          onClose()
        }.keyboardShortcut(.defaultAction).blitzButton(.accent)
          .disabled(preference.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }
  }
}
