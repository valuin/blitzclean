import SwiftUI

/// Git worktrees across project folders and AI sessions, largest first, with a safe Remove.
struct WorktreeCleanupView: View {
  @ObservedObject var model: DeveloperBrowserModel
  @ObservedObject var processes: DevProcessModel
  @ObservedObject var workspaces: WorkspaceController
  let history: CleanupOverviewModel
  @Binding var pending: PendingProcessAction?

  private struct Entry: Identifiable {
    let artifact: DeveloperArtifact
    /// Why the worktree has to stay while something uses it; Remove anyway never bypasses this.
    let use: String?

    var id: String { artifact.id }
    var isMerged: Bool { use == nil && artifact.blocker == nil }
    var canForce: Bool { use == nil && DeveloperArtifactCleanup.canForce(artifact) }
    var reason: String? { use ?? artifact.blocker }
  }

  var body: some View {
    let entries = model.artifacts.filter { $0.kind == .worktree }
      .map { Entry(artifact: $0, use: use($0)) }
      .sorted { ($0.artifact.bytes ?? 0) > ($1.artifact.bytes ?? 0) }
    let merged = entries.filter(\.isMerged)
    BlitzStorageSection(
      title: "Git worktrees", detail: detail(entries.count, merged: merged.count),
      showsContent: !entries.isEmpty || model.isScanning
    ) {
      VStack(alignment: .leading, spacing: 0) {
        if model.isScanning {
          HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(model.progress).font(BlitzType.body).foregroundStyle(BlitzUI.secondaryText)
              .lineLimit(1).truncationMode(.middle)
            Spacer()
            Button("Stop scan") { model.cancel() }.blitzButton(.quiet).controlSize(.small)
          }.padding(.horizontal, 12).padding(.bottom, 8)
        } else if model.limited {
          BlitzStatusLine(text: model.progress, tone: .working)
            .padding(.horizontal, 12).padding(.bottom, 8)
        }
        if !merged.isEmpty {
          let bytes = merged.reduce(0) { $0 + ($1.artifact.bytes ?? 0) }
          Button(
            merged.count == 1
              ? "Remove 1 merged worktree (\(ByteText.compact(bytes)))…"
              : "Remove \(merged.count) merged worktrees (\(ByteText.compact(bytes)))…"
          ) { confirm(merged.map(\.artifact), force: false) }
          .blitzButton(.accent).disabled(!model.deleting.isEmpty)
          .padding(.horizontal, 12).padding(.bottom, 12)
        }
        LazyVStack(spacing: 0) { ForEach(entries) { row($0) } }
      }
    }
  }

  private func detail(_ count: Int, merged: Int) -> String {
    if count == 0 {
      return model.isScanning ? "Looking for worktrees in your projects" : "No worktrees found"
    }
    return merged == 0
      ? "None are merged yet. Removing one keeps its branch and commits."
      : "Merged worktrees are safe to remove. Their branches and commits stay."
  }

  private func row(_ entry: Entry) -> some View {
    let artifact = entry.artifact
    let message = model.messages[artifact.id]
    return HStack(spacing: 12) {
      TechnologyIcon(technology: artifact.technology, size: 24)
      VStack(alignment: .leading, spacing: 2) {
        Text(branch(artifact)).font(BlitzType.callout).lineLimit(1).truncationMode(.middle)
        Text(message ?? entry.reason ?? merge(artifact)).font(BlitzType.caption)
          .foregroundStyle(message == nil ? BlitzUI.secondaryText : BlitzUI.warning)
          .lineLimit(1).truncationMode(.middle)
      }.frame(maxWidth: .infinity, alignment: .leading).help(artifact.path)
      Text(artifact.bytes.map(ByteText.full) ?? "—").font(BlitzType.callout).monospacedDigit()
        .foregroundStyle(BlitzUI.secondaryText)
      Group {
        if entry.isMerged || entry.canForce {
          BlitzProcessButton(
            title: "Remove…", label: "Remove \(artifact.name)",
            isBusy: model.deleting.contains(artifact.id)
          ) { confirm([artifact], force: !entry.isMerged) }
        }
      }.frame(width: 96, alignment: .trailing)
      BlitzActionMenu(label: "More actions for \(artifact.name)") {
        Button("Show in Finder") { Finder.reveal(artifact.path) }
        Button("Copy path") { Pasteboard.copy(artifact.path) }
      }
    }.blitzRow()
  }

  private func branch(_ artifact: DeveloperArtifact) -> String {
    artifact.worktree?.record.branch?.replacingOccurrences(of: "refs/heads/", with: "")
      ?? artifact.name
  }

  private func merge(_ artifact: DeveloperArtifact) -> String {
    guard let git = artifact.worktree else { return "" }
    let base = git.base.map {
      " into "
        + $0.replacingOccurrences(of: "refs/remotes/", with: "")
        .replacingOccurrences(of: "refs/heads/", with: "")
    }
    return git.merge.rawValue + (base ?? "")
  }

  private func use(_ artifact: DeveloperArtifact) -> String? {
    if workspaces.preferences.contains(where: {
      $0.keepRunning
        && DeveloperPath.contains(.init(path: artifact.projectPath, root: $0.directory))
    }) {
      return "Project is set to keep running"
    }
    if processes.resources.contains(where: {
      $0.directory.map { DeveloperPath.contains(.init(path: $0, root: artifact.projectPath)) }
        ?? false
    }) {
      return "A process is running in this worktree"
    }
    return nil
  }

  private func confirm(_ worktrees: [DeveloperArtifact], force: Bool) {
    let bytes = worktrees.reduce(0) { $0 + ($1.bytes ?? 0) }
    let reason: String =
      switch worktrees.first?.blocker {
      case "Has ignored files. Review them first.":
        "It holds files Git ignores, such as node_modules or build output."
      case "Uncommitted or untracked files":
        "It has uncommitted or untracked files, which are deleted permanently."
      default:
        "Its branch is not merged into the base branch yet."
      }
    let note =
      force
      ? "\(reason) The branch and its commits stay, so committed work can be checked out again."
      : "Git checks again that each is merged and has no local changes, then removes the folder. Branches stay."
    let model = model
    let history = history
    pending = .init(
      title: worktrees.count == 1
        ? "Remove worktree \(worktrees[0].name)?" : "Remove \(worktrees.count) merged worktrees?",
      message: worktrees.map(\.path).joined(separator: "\n") + "\n\n" + note,
      confirmTitle: force ? "Remove anyway" : "Remove \(ByteText.compact(bytes))",
      perform: {
        for worktree in worktrees {
          model.remove(.init(artifact: worktree, history: history, force: force))
        }
      })
  }
}
