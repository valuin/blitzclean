import Foundation
import Testing

@testable import BlitzClean

struct AppsListingTests {
  private struct ProcessFixture {
    let id: Int32
    let app: String
    let megabytes: UInt64
    let cpu: Double
  }

  private func rows(sort: AppSort, query: String = "", stopped: Set<Int32> = []) -> [AppRow] {
    let resources = [
      ProcessFixture(id: 10, app: "Alpha", megabytes: 900, cpu: 1),
      ProcessFixture(id: 20, app: "Bravo", megabytes: 300, cpu: 40),
      ProcessFixture(id: 30, app: "Charlie", megabytes: 100, cpu: 2),
    ].map { fixture in
      ResourceProcess(
        processID: fixture.id, parentProcessID: 1, name: fixture.app, owner: fixture.app,
        directory: nil, memoryBytes: fixture.megabytes * 1_000_000, cpuPercent: fixture.cpu,
        isTool: false,
        executable: "/Applications/\(fixture.app).app/Contents/MacOS/\(fixture.app)")
    }
    return AppsListing.rows(
      .init(
        consumers: ResourceConsumers.build(
          .init(threads: [], resources: resources, stopped: stopped)),
        threads: [:], activity: ConsumerActivity(), lowPriority: [], apps: [], crashes: [],
        system: [], query: query, sort: sort, now: .now))
  }

  @Test func sortsByTheChosenColumn() {
    #expect(rows(sort: .memory).map(\.name) == ["Alpha", "Bravo", "Charlie"])
    #expect(rows(sort: .cpu).map(\.name) == ["Bravo", "Charlie", "Alpha"])
  }

  @Test func rowsThatNeedTheUserStayOnTop() {
    let rows = rows(sort: .memory, stopped: [30])
    #expect(rows.first?.name == "Charlie")
    #expect(rows.first?.state?.title == "Paused")
  }

  @Test func searchKeepsMatchingRows() {
    #expect(rows(sort: .memory, query: "brav").map(\.name) == ["Bravo"])
  }
}

struct DriveUsageTests {
  @Test func largestGroupComesFirstAndMacOSLast() {
    func unit(_ id: String, _ group: DriveGroup, _ gigabytes: UInt64) -> DriveUnit {
      DriveUnit(
        id: id, title: id, detail: "", group: group, paths: [], removal: .deleteContents,
        minimumAge: 0, bytes: gigabytes * 1_000_000_000, folders: 0, partial: false)
    }
    let breakdown = DriveBreakdown(
      units: [
        unit("macos", .system, 90), unit("npm", .caches, 5), unit("documents", .personal, 40),
        unit("logs", .caches, 7),
      ],
      capacity: .init(total: 500_000_000_000, available: 0, purgeable: 0, system: 0, swap: 0),
      scannedAt: .now)
    let bands = DriveUsage.bands(breakdown, rank: [:])
    #expect(bands.map(\.group) == [.personal, .caches, .system])
    #expect(bands[1].units.map(\.id) == ["logs", "npm"])
  }
}

struct WorkspaceListingTests {
  private func group(_ paths: [String]) -> RepoGroup {
    RepoGroup(
      commonDirectory: "/repo/.git", name: "repo", primaryPath: "/repo",
      active: paths.map {
        RepoWorktree(path: $0, checkout: nil, isPrimary: false, project: nil, agents: [])
      }, idle: [])
  }

  @Test func repositoryWithOneWorktreeIsOneRow() {
    #expect(WorkspaceProjectsView.Item.rows(group(["/repo"])).map(\.id) == ["worktree:/repo"])
    #expect(
      WorkspaceProjectsView.Item.rows(group(["/repo", "/other"])).map(\.id)
        == ["repo:/repo/.git", "worktree:/repo", "worktree:/other"])
  }
}
