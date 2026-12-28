import Foundation
import Testing

@testable import BlitzClean

struct PerformanceBenchmarks {
  @Test func liveReadOnlyScans() async throws {
    guard let mode = ProcessInfo.processInfo.environment["BLITZCLEAN_BENCHMARK"] else { return }
    guard mode != "audit" else { return }
    if mode == "storage" {
      let start = Date.now
      let result = StorageBreakdownScanner(timing: { timing in
        print("BENCH \(timing.stage): \(timing.seconds)s")
        fflush(stdout)
      }).scan(
        .init(
          projectRoot: nil,
          onUpdate: { update in
            let label: String
            switch update {
            case .category(let category): label = category.id
            case .simulators: label = "simulators"
            }
            print("BENCH storage progress \(label): \(Date.now.timeIntervalSince(start))s")
            fflush(stdout)
          }))
      let elapsed = Date.now.timeIntervalSince(start)
      print("BENCH storage total: \(elapsed)s; \(result.categories.count) categories")
      #expect(elapsed < 25, "Cleanup scan exceeds the 25-second local scan budget")
    } else {
      for iteration in 1...3 {
        var start = Date.now
        let processes = await DevProcessScanner().snapshot()
        print(
          "BENCH processes \(iteration): \(Date.now.timeIntervalSince(start))s; \(processes.resources.count) processes"
        )
        start = .now
        _ = SystemMetricsProvider().snapshot()
        print("BENCH system metrics \(iteration): \(Date.now.timeIntervalSince(start))s")
        start = .now
        let caches = CacheCleaner.scan(.init(rules: CacheRule.standard, date: .now))
        print(
          "BENCH quick caches \(iteration): \(Date.now.timeIntervalSince(start))s; \(caches.candidates.count) candidates"
        )
        start = .now
        _ = try? DockerStorageService().load()
        print("BENCH docker \(iteration): \(Date.now.timeIntervalSince(start))s")
        fflush(stdout)
      }
    }
  }
}
