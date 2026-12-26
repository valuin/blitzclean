import AppKit
import SwiftUI

/// The details of the selected row on Projects.
extension WorkspaceProjectsView {
  @ViewBuilder func detail(_ item: Item) -> some View {
    switch item {
    case .agents: agentsDetail
    case .repo(let group): repoDetail(group, item: item)
    case .worktree(let worktree, let group): worktreeDetail(worktree, group: group, item: item)
    case .project(let project): projectDetail(project, item: item)
    case .leftover(let process): leftoverDetail(process, item: item)
    }
  }

  // MARK: Agents

  /// Whether another agent still fits in memory; starting one too many slows or crashes the Mac.
  @ViewBuilder private var agentsDetail: some View {
    let pressure = processes.pressure.risk
    let budget = AgentBudget.make(
      .init(
        agents: processes.threads, availableBytes: monitor.snapshot.ramAvailable,
        pressure: pressure))
    let paused = processes.threads.filter(\.isPaused).count
    BlitzDetailHeader(
      title: "All AI agents",
      status: budget.room == 0
        ? "No memory left for another"
        : budget.room == 1 ? "Room for 1 more" : "Room for about \(budget.room) more",
      tone: budget.room > 1
        ? .muted : budget.room == 0 && pressure >= .warning ? .critical : .warning
    ) { icon(.agents, size: 40) }
    BlitzFacts([
      ("Running", "\(budget.sessions)"),
      ("Paused", paused == 0 ? nil : "\(paused)"),
      ("Memory", ByteText.full(budget.memoryBytes)),
      ("Memory each, about", ByteText.compact(budget.typicalBytes)),
    ])
    BlitzDetailNote(budget.mix.joined(separator: ", "))
    if budget.room == 0 {
      BlitzDetailNote("Starting another slows every app. Finish or stop one first.")
    }
  }

  // MARK: Repositories and worktrees

  @ViewBuilder private func repoDetail(_ group: RepoGroup, item: Item) -> some View {
    BlitzDetailHeader(title: group.name, status: nil, tone: .muted) { icon(item, size: 40) }
    BlitzFacts([
      ("Folder", HomePath.short(group.primaryPath)),
      ("Agents", group.agentCount == 0 ? nil : "\(group.agentCount)"),
      ("Worktrees in use", "\(group.active.count)"),
      ("Other worktrees", group.idle.isEmpty ? nil : "\(group.idle.count)"),
      ("Memory", ByteText.full(group.memoryBytes)),
    ])
    BlitzDetailButton(title: "Show in Finder") { Finder.reveal(group.primaryPath) }
    otherWorktrees(group)
  }

  @ViewBuilder private func otherWorktrees(_ group: RepoGroup) -> some View {
    if !group.idle.isEmpty {
      VStack(alignment: .leading, spacing: 8) {
        BlitzGroupLabel(title: "Other worktrees")
        ForEach(group.idle, id: \.path) { record in
          Button {
            Finder.reveal(record.path)
          } label: {
            Text(record.branch.map(Self.branchName) ?? PathName.last(record.path))
              .font(BlitzType.body).foregroundStyle(BlitzUI.supportingText)
              .lineLimit(1).truncationMode(.middle)
              .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }.buttonStyle(.plain).blitzPointingHand().help("Show \(record.path) in Finder")
        }
      }
    }
  }

  @ViewBuilder private func worktreeDetail(
    _ worktree: RepoWorktree, group: RepoGroup, item: Item
  ) -> some View {
    let checkout = worktree.checkout
    BlitzDetailHeader(title: title(item), status: nil, tone: .muted) { icon(item, size: 40) }
    BlitzFacts([
      ("Branch", group.active.count == 1 ? checkout?.branch : nil),
      ("Folder", HomePath.short(worktree.path)),
      ("Uncommitted files", checkout.flatMap { $0.changes == 0 ? nil : "\($0.changes)" }),
      ("Commits to push", checkout.flatMap { $0.ahead == 0 ? nil : "\($0.ahead)" }),
      ("Commits to pull", checkout.flatMap { $0.behind == 0 ? nil : "\($0.behind)" }),
      ("Memory", ByteText.full(worktree.memoryBytes)),
      ("CPU", worktree.project.map { CPUText.whole($0.cpuPercent) }),
      ("Running", Self.workSummary(worktree)),
    ])
    if let project = worktree.project { controls(project, hasAgents: !worktree.agents.isEmpty) }
    if !worktree.agents.isEmpty { agentButtons(worktree.agents) }
    BlitzDetailButton(title: "Show in Finder") { Finder.reveal(worktree.path) }
    if let project = worktree.project { options(project) }
    if group.active.count == 1 { otherWorktrees(group) }
  }

  @ViewBuilder private func agentButtons(_ agents: [AIThread]) -> some View {
    let paused = agents.allSatisfy(\.isPaused)
    let noun = agents.count == 1 ? "agent" : "\(agents.count) agents"
    let busy = agents.contains { processes.stoppingThreads.contains($0.id) }
    VStack(spacing: 8) {
      BlitzDetailButton(title: paused ? "Resume \(noun)" : "Pause \(noun)") {
        for agent in agents {
          if paused { processes.resumeThread(agent) } else { processes.pauseThread(agent) }
        }
      }.disabled(busy)
      BlitzDetailButton(title: "Stop \(noun)", isBusy: busy) {
        for agent in agents { processes.stopThread(agent, force: false) }
      }
    }
  }

  // MARK: Projects

  @ViewBuilder private func projectDetail(_ project: WorkspaceProject, item: Item) -> some View {
    let isFolder = !project.directory.hasPrefix("docker:")
    let programs = Dictionary(grouping: project.resources, by: \.name)
      .sorted { $0.value.count > $1.value.count }.prefix(4)
      .map { $0.value.count == 1 ? $0.key : "\($0.value.count) \($0.key)" }
    BlitzDetailHeader(
      title: project.preference.name,
      status: project.isRunning ? nil : "Not running", tone: .muted
    ) { icon(item, size: 40) }
    BlitzFacts([
      ("Folder", isFolder ? HomePath.short(project.directory) : nil),
      ("Memory", project.resources.isEmpty ? nil : ByteText.full(project.memoryBytes)),
      ("CPU", project.resources.isEmpty ? nil : CPUText.whole(project.cpuPercent)),
      ("Containers", project.containers.isEmpty ? nil : "\(project.containers.count)"),
      ("Start command", project.preference.startCommand),
    ])
    if !programs.isEmpty { BlitzDetailNote("Running " + programs.joined(separator: ", ")) }
    controls(project)
    if isFolder {
      BlitzDetailButton(title: "Show in Finder") { Finder.reveal(project.directory) }
    }
    options(project)
  }

  /// Opens its local servers, and starts or stops it.
  @ViewBuilder private func controls(
    _ project: WorkspaceProject, hasAgents: Bool = false
  ) -> some View {
    let ports = project.servers.flatMap(\.listeningPorts)
    let busy =
      processes.actingProjects.contains(project.directory)
      || docker.acting.contains(project.directory)
      || project.servers.contains { processes.stoppingIDs.contains($0.id) }
    VStack(spacing: 8) {
      ForEach(Array(Set(ports)).sorted().prefix(4), id: \.self) { port in
        BlitzDetailButton(title: "Open localhost:\(String(port))") {
          if let url = URL(string: "http://localhost:\(port)") { NSWorkspace.shared.open(url) }
        }
      }
      if processes.projectTargets[project.directory] != nil || !project.servers.isEmpty
        || project.containers.contains(where: \.running)
      {
        BlitzDetailButton(title: hasAgents ? "Stop everything" : "Stop", isBusy: busy) {
          stopWorkspace(project)
        }
        .disabled(project.preference.keepRunning)
        if project.preference.keepRunning {
          BlitzDetailNote("Turn off Keep running to stop it.")
        } else if let impact = stopImpact(project) {
          BlitzDetailNote(impact)
        }
      } else if !project.containers.isEmpty {
        BlitzDetailButton(title: "Start", emphasis: .accent, isBusy: busy) {
          Task {
            _ = await docker.apply(
              .init(directory: project.directory, containers: project.containers, start: true))
          }
        }
      } else if project.preference.startCommand != nil {
        BlitzDetailButton(
          title: "Start", emphasis: .accent, isBusy: controller.starting.contains(project.id)
        ) {
          controller.start(.init(preference: project.preference, existingServers: project.servers))
          processes.refresh()
        }
      }
    }
    if let message = processes.projectMessages[project.directory] {
      BlitzStatusLine(text: message, tone: .working)
    }
  }

  @ViewBuilder private func options(_ project: WorkspaceProject) -> some View {
    let isFolder = !project.directory.hasPrefix("docker:")
    let target = processes.projectTargets[project.directory]
    let keepRunning = project.preference.keepRunning
    if isFolder {
      VStack(alignment: .leading, spacing: 0) {
        BlitzDetailToggle(title: "Keep running", isOn: keepRunning) {
          controller.keep(.init(preference: project.preference, keep: $0))
        }
        if target != nil, !keepRunning {
          BlitzDetailToggle(
            title: "Pause when memory runs low",
            isOn: processes.autoPauseDirectories.contains(project.directory)
          ) { processes.setAutoPause(.init(directory: project.directory, enabled: $0)) }
        }
      }
    }
    BlitzActionMenu(label: "More actions for \(project.preference.name)", title: "More") {
      if let target {
        Button(target.isPaused ? "Resume" : "Pause") { processes.pauseProject(target) }
          .disabled(keepRunning && !target.isPaused)
          .help("A paused project uses no CPU but keeps its memory.")
      }
      if isFolder {
        Button("Edit name and start command…") { editing = project.preference }
        Button("Copy path") { Pasteboard.copy(project.directory) }
      }
      if !project.containers.isEmpty {
        Button("Move containers to a project…") {
          guard let path = Finder.chooseFolder() else { return }
          docker.assign(.init(containers: project.containers, directory: path))
        }
      }
    }
  }

  // MARK: Leftovers

  @ViewBuilder private func leftoverDetail(_ process: LeftoverProcess, item: Item) -> some View {
    BlitzDetailHeader(title: process.title, status: nil, tone: .muted) { icon(item, size: 40) }
    BlitzDetailNote("The app or terminal that started it has closed.")
    BlitzFacts([
      ("Folder", process.workingDirectory.map(HomePath.short)),
      ("Memory", process.memoryBytes.map(ByteText.full)),
      ("CPU", CPUText.whole(process.cpuPercent)),
      ("Running for", DurationText.since(process.startedAt)),
      ("Process ID", "\(process.processID)"),
    ])
    VStack(alignment: .leading, spacing: 8) {
      BlitzDetailButton(
        title: "Quit", emphasis: .accent,
        isBusy: processes.stoppingLeftovers.contains(process.processID)
      ) { processes.quitLeftovers(.init(targets: [process], force: false)) }
      if let directory = process.workingDirectory {
        BlitzDetailButton(title: "Show folder in Finder") { Finder.reveal(directory) }
      }
      BlitzActionMenu(label: "More actions for \(process.title)", title: "More") {
        Button("Hide \(process.executableName) from this list") {
          processes.setLeftoverName(.init(name: process.executableName, hidden: true))
        }
        Button("Copy process ID") { Pasteboard.copy(String(process.processID)) }
        Divider()
        Button("Force quit…", role: .destructive) { pending = pendingAction(.forceQuit(process)) }
      }
    }
    if let message = processes.leftoverMessage { BlitzStatusLine(text: message, tone: .working) }
  }

  // MARK: Text and actions

  /// Plain account of what Stop ends and what it leaves alone.
  func stopImpact(_ project: WorkspaceProject) -> String? {
    let processCount =
      processes.projectTargets[project.directory]?.identities.count ?? project.servers.count
    let containers = project.containers.filter(\.running).count
    guard processCount > 0 || containers > 0 else { return nil }
    var ends: [String] = []
    if processCount > 0 {
      ends.append(processCount == 1 ? "1 dev process" : "\(processCount) dev processes")
    }
    if containers > 0 {
      ends.append(containers == 1 ? "1 Docker container" : "\(containers) Docker containers")
    }
    let stopped = min(
      project.memoryBytes,
      processes.projectTargets[project.directory]?.memoryBytes
        ?? project.servers.reduce(0) { $0 + $1.memoryBytes })
    let frees = stopped > 0 ? " and frees about \(ByteText.compact(stopped))" : ""
    return
      "Ends \(ends.joined(separator: " and "))\(frees). Code, files and database volumes stay."
  }

  func stopWorkspace(_ project: WorkspaceProject) {
    if let target = processes.projectTargets[project.directory] {
      processes.stopProjectWorkers(target)
    } else if !project.servers.isEmpty {
      processes.stopProject(project.servers.map { processes.stopRequest($0) })
    }
    if !project.containers.isEmpty {
      Task {
        _ = await docker.apply(
          .init(directory: project.directory, containers: project.containers, start: false))
      }
    }
  }

  /// What runs in a worktree: agents first, then programs grouped by name, such as `node ×4`.
  static func workSummary(_ worktree: RepoWorktree) -> String {
    var parts: [String] = []
    let tools = Dictionary(grouping: worktree.agents, by: \.tool.title)
    for (title, agents) in tools.sorted(by: { $0.value.count > $1.value.count }) {
      let paused = agents.filter(\.isPaused).count
      parts.append(
        (agents.count == 1 ? title : "\(title) ×\(agents.count)")
          + (paused > 0 ? " (\(paused) paused)" : ""))
    }
    let agentIDs = Set(worktree.agents.flatMap(\.processIDs))
    let programs = Dictionary(
      grouping: (worktree.project?.resources ?? []).filter { !agentIDs.contains($0.processID) },
      by: \.name)
    for (name, group) in programs.sorted(by: { $0.value.count > $1.value.count }).prefix(3) {
      parts.append(group.count == 1 ? name : "\(name) ×\(group.count)")
    }
    let others = programs.count - min(3, programs.count)
    if others > 0 { parts.append("\(others) more") }
    return parts.isEmpty ? "Nothing" : parts.joined(separator: ", ")
  }

  static func branchName(_ reference: String) -> String {
    reference.hasPrefix("refs/heads/") ? String(reference.dropFirst(11)) : reference
  }
}
