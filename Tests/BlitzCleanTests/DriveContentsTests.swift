import Foundation
import Testing

@testable import BlitzClean

struct DriveContentsTests {
  @Test func folderRulesKeepPrecedenceWithoutReusingThePreviousFilename() {
    var classifier = DriveFileCategory.Classifier()
    let root = "/Volumes/Work/"
    for (path, expected) in [
      ("Captures/clip.MOV...", DriveFileCategory.recordings), ("Captures/music.wav", .audio),
      ("Captures/Exports/movie.mp4", .exports), ("Captures/Exports/.NEXT/file", .builds),
      ("Captures/Exports/.NEXT/Tool.APP/a.mp4", .applications),
      ("Clip source takes/clip.mxf", .recordings), ("Exports-old/clip.mp4", .videos),
      ("photo.jpeg", .photos), ("Exports/\u{301}movie.mp4", .videos),
      ("Exports/movie.mp4", .exports), ("Exports", .other),
    ] {
      let result = classifier.classify((root + path).dropFirst(root.count))
      #expect(result.category == expected)
      #expect(result.buildFolder == (expected == .builds ? root + "Captures/Exports/.NEXT" : nil))
    }
  }

  @Test func buildTotalsUseTheFirstAbsoluteBuildFolderOnlyForRelativeBuilds() {
    var classifier = DriveFileCategory.Classifier()
    let root = "/Work/.build/nested/"
    let image = classifier.classify((root + "logo.png").dropFirst(root.count))
    #expect(image.category == .photos)
    #expect(image.buildFolder == nil)
    let build = classifier.classify((root + "node_modules/package/code").dropFirst(root.count))
    #expect(build.buildFolder == "/Work/.build")
  }

  @Test func aBuildFilenameNeverSuppliesTheFolderForItsSibling() {
    var classifier = DriveFileCategory.Classifier()
    let root = "/Work/"
    // The leading combining mark joins the slash when the root is dropped. The relative
    // path starts with node_modules, but the absolute path has no such component.
    let directory = root + "\u{301}node_modules/"
    let first = classifier.classify((directory + ".build").dropFirst(root.count))
    let sibling = classifier.classify((directory + "index.js").dropFirst(root.count))
    #expect(first.buildFolder == directory + ".build")
    #expect(sibling.category == .builds)
    #expect(sibling.buildFolder == nil)
  }

  @Test func categoriesMeasureEveryAllocatedFileAndCountHardLinksOnce() async throws {
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    var expected: [DriveFileCategory: UInt64] = [:]
    for (index, item) in [
      ("Recordings/clip.mov", DriveFileCategory.recordings), ("Exports/clip.mov", .exports),
      ("Photos/pic.heic", .photos), ("Tools/Studio.app/Contents/main", .applications),
      ("project/node_modules/code", .builds), ("notes.txt", .other),
    ].enumerated() {
      let url = root.appendingPathComponent(item.0)
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(repeating: UInt8(index), count: 16384).write(to: url)
      expected[item.1] = try #require(ReviewFile.read(url.path)).bytes
    }
    try FileManager.default.linkItem(
      at: root.appendingPathComponent("Exports/clip.mov"),
      to: root.appendingPathComponent("Exports/copy.mov"))
    let scan = await DriveFileScanner.scan(
      .init(
        roots: [root.path], minimumBytes: 0, resultLimit: 0, categorize: true, progress: { _ in }))
    let contents = try #require(scan.contents)
    let physicalRoot = try #require(ReviewFile.canonicalPath(root.path))
    #expect(scan.complete)
    #expect(contents.bytes == expected)
    #expect(contents.largest[.exports]?.count == 1)
    #expect(
      contents.buildFolders[physicalRoot + "/project/node_modules"]
        == expected[.builds])
    #expect(
      scan.folderBytes[physicalRoot + "/Recordings"] == expected[.recordings])
  }

  @Test func growthExcludesIncompleteFoldersFromEitherScan() {
    let old = DriveFolderReading(date: .now, bytes: ["A": 20, "B": 5, "C": 30], incomplete: ["B"])
    let new = DriveFolderReading(
      date: .now, bytes: ["A": 30, "B": 25, "C": 40, "D": 60], incomplete: ["C"])
    let growth = new.growth(since: old)
    #expect(growth.map(\.key) == ["D", "A"])
    #expect(growth.map(\.value) == [60, 10])
  }

  @Test func protectedFoldersCoverChildrenAndParentRemovals() {
    #expect(DriveKeptFolders.overlaps(("calls", "calls/current/clip.mov")))
    #expect(DriveKeptFolders.overlaps(("calls/current", "calls")))
    #expect(!DriveKeptFolders.overlaps(("calls", "calls-export")))
  }
}
