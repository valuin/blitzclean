import Foundation

enum MemoryProcessRanking {
  struct Input {
    let processes: [ResourceProcess]
    let query: String
    var sort = AppSort.memory
  }

  /// Matching processes in the chosen order; ones macOS would not let us measure come last.
  static func ranked(_ input: Input) -> [ResourceProcess] {
    let query = input.query.trimmingCharacters(in: .whitespacesAndNewlines)
    return input.processes.filter { process in
      query.isEmpty
        || [process.name, process.owner, String(process.processID), process.directory ?? ""]
          .contains { $0.localizedCaseInsensitiveContains(query) }
    }.sorted { left, right in
      switch input.sort {
      case .cpu where left.cpuPercent != right.cpuPercent:
        return left.cpuPercent > right.cpuPercent
      case .name:
        let order = left.name.localizedStandardCompare(right.name)
        if order != .orderedSame { return order == .orderedAscending }
      default: break
      }
      switch (left.memoryBytes, right.memoryBytes) {
      case (.some(let lhs), .some(let rhs)):
        return lhs == rhs ? left.processID < right.processID : lhs > rhs
      case (.some, .none): return true
      case (.none, .some): return false
      case (.none, .none): return left.processID < right.processID
      }
    }
  }
}
