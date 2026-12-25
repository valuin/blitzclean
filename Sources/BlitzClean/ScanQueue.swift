import Foundation

/// Folders waiting to be walked, shared by a few workers. A worker that finds the queue empty waits,
/// since another may still add part of the folder it is walking.
final class ScanQueue<Item: Sendable>: @unchecked Sendable {
  private let condition = NSCondition()
  private var items: [Item]
  private var walking = 0
  private var idle = 0

  init(_ items: [Item]) { self.items = items }

  /// Runs `walk` on every item, including those added meanwhile, and returns when all are done.
  func drain(workers: Int, _ walk: @Sendable (Item) -> Void) {
    DispatchQueue.concurrentPerform(iterations: workers) { _ in
      while let item = take() {
        walk(item)
        finish()
      }
    }
  }

  /// Takes `item` only when a worker has nothing to do; otherwise the caller walks it itself.
  func offer(_ item: @autoclosure () -> Item) -> Bool {
    condition.lock()
    defer { condition.unlock() }
    guard idle > items.count else { return false }
    items.append(item())
    condition.signal()
    return true
  }

  private func take() -> Item? {
    condition.lock()
    defer { condition.unlock() }
    while items.isEmpty, walking > 0 {
      idle += 1
      condition.wait()
      idle -= 1
    }
    guard let item = items.popLast() else { return nil }
    walking += 1
    return item
  }

  private func finish() {
    condition.lock()
    defer { condition.unlock() }
    walking -= 1
    if walking == 0 { condition.broadcast() }
  }
}
