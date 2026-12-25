import Foundation
import Testing

@testable import BlitzClean

struct ScanQueueTests {
  private final class Tally: @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [Int: Int] = [:]
    func add(_ value: Int) { lock.withLock { counts[value, default: 0] += 1 } }
    var all: [Int: Int] { lock.withLock { counts } }
  }

  /// Node n has children 2n and 2n+1, as a folder has subfolders.
  private func walk(_ node: Int, _ queue: ScanQueue<Int>, _ tally: Tally) {
    tally.add(node)
    for child in [node * 2, node * 2 + 1] where child < 20_000 {
      if !queue.offer(child) { walk(child, queue, tally) }
    }
  }

  @Test(arguments: [1, 3]) func everyFolderIsWalkedOnceHoweverItIsShared(workers: Int) {
    let queue = ScanQueue([1])
    let tally = Tally()
    queue.drain(workers: workers) { walk($0, queue, tally) }
    #expect(tally.all == Dictionary(uniqueKeysWithValues: (1..<20_000).map { ($0, 1) }))
  }

  @Test func emptyQueueEndsAtOnce() {
    ScanQueue<Int>([]).drain(workers: 3) { _ in Issue.record("Nothing to walk") }
  }

  @Test func parentIsTheFolderAbove() {
    let parents = ["/Library", "/Users/me/Library", "/Users/me/Ünï/x.asset"].map {
      DriveCatalog.Folder(path: $0, name: "", inherited: nil).parent
    }
    #expect(parents == ["/", "/Users/me", "/Users/me/Ünï"])
  }
}
