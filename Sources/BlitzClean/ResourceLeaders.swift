import SwiftUI

/// An app or process group that led CPU or RAM use during a history range.
struct ResourceLeader: Identifiable, Equatable {
  let name: String
  let peak: Double
  let peakAt: Date
  /// Whole-Mac CPU or RAM ratio at the moment of the peak.
  let systemAtPeak: Double?
  /// Approximate time this group was the top user; archived points cover five minutes each.
  let leadDuration: TimeInterval
  var id: String { name }
}

enum ResourceLeaders {
  struct Input {
    let samples: [ResourceSample]
    let kind: ResourceKind
    let seconds: TimeInterval
  }

  static func rank(_ input: Input) -> [ResourceLeader] {
    let cutoff = (input.samples.last?.date ?? .now).addingTimeInterval(-input.seconds)
    let visible = input.samples.filter { $0.date >= cutoff }
    var leaders: [String: ResourceLeader] = [:]
    for (index, sample) in visible.enumerated() {
      guard let lead = input.kind == .cpu ? sample.cpuLead : sample.memoryLead else { continue }
      let next =
        index + 1 < visible.count ? visible[index + 1].date : sample.date.addingTimeInterval(2)
      let span = min(max(0, next.timeIntervalSince(sample.date)), 300)
      let system = input.kind.value(sample)
      let previous = leaders[lead.name]
      let isPeak = previous.map { lead.value > $0.peak } ?? true
      leaders[lead.name] = ResourceLeader(
        name: lead.name,
        peak: isPeak ? lead.value : previous?.peak ?? lead.value,
        peakAt: isPeak ? sample.date : previous?.peakAt ?? sample.date,
        systemAtPeak: isPeak ? system : previous?.systemAtPeak,
        leadDuration: (previous?.leadDuration ?? 0) + span)
    }
    return leaders.values.sorted {
      $0.peak == $1.peak ? $0.name < $1.name : $0.peak > $1.peak
    }
  }
}
