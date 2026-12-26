import Foundation

/// The one figure beside a page name in the sidebar. A page with nothing to report shows its name only.
struct SidebarValue: Equatable {
  struct Input {
    let snapshot: SystemSnapshot
    let frozenApps: Int
    let agents: Int
    let missingPermissions: Int
  }

  let text: String
  let tone: BlitzStatusTone

  static func all(_ input: Input) -> [CleanPage: SidebarValue] {
    var result: [CleanPage: SidebarValue] = [:]
    if input.frozenApps > 0 {
      result[.apps] = .init(text: "\(input.frozenApps) frozen", tone: .warning)
    }
    if input.agents > 0 {
      result[.projects] = .init(
        text: input.agents == 1 ? "1 agent" : "\(input.agents) agents", tone: .muted)
    }
    if input.snapshot.diskTotal > 0 {
      result[.storage] = .init(
        text: "\(ByteText.compact(input.snapshot.diskAvailable)) free",
        tone: MenuBarTones.disk(input.snapshot))
    }
    if input.missingPermissions > 0 {
      result[.settings] = .init(text: "\(input.missingPermissions) to allow", tone: .warning)
    }
    return result
  }
}
