import SwiftUI

extension BlitzStatusTone {
  /// The fill for a reading: neutral ink, or the tone's color when it needs attention.
  var meterColor: Color {
    switch self {
    case .warning, .critical: color
    case .good, .working, .muted: BlitzUI.supportingText
    }
  }
}

/// A thin capsule meter: neutral track, tone-colored fill that eases to each new value.
struct BlitzMeter: View {
  let fraction: Double
  let tone: BlitzStatusTone
  let height: CGFloat

  var body: some View {
    ZStack {
      Capsule().fill(BlitzUI.selectedFill)
      BlitzMeterFill(fraction: min(1, max(0, fraction)), color: tone.meterColor)
    }
    .frame(height: height)
    .accessibilityHidden(true)
  }
}

/// Progress for long work: a filling bar when the share done is known, a moving segment when it is not.
struct BlitzProgressBar: View {
  let fraction: Double?
  let height: CGFloat
  @State private var phase = -0.4

  var body: some View {
    GeometryReader { geometry in
      let width = geometry.size.width
      ZStack(alignment: .leading) {
        Capsule().fill(BlitzUI.controlFill)
        if let fraction {
          Capsule().fill(BlitzUI.supportingText)
            .frame(width: max(height, width * min(1, max(0, fraction))))
            .animation(.easeOut(duration: 0.3), value: fraction)
        } else {
          Capsule().fill(BlitzUI.secondaryText).frame(width: width * 0.3)
            .offset(x: width * phase)
        }
      }.clipShape(Capsule())
    }
    .frame(height: height)
    .onAppear {
      guard fraction == nil else { return }
      var loop = Transaction(
        animation: .easeInOut(duration: 1.3).repeatForever(autoreverses: false))
      loop.showsOngoingWork = true
      withTransaction(loop) { phase = 1.05 }
    }
    .accessibilityElement()
    .accessibilityLabel("Progress")
    .accessibilityValue(fraction.map { "\(Int(($0 * 100).rounded())) percent" } ?? "In progress")
  }
}
