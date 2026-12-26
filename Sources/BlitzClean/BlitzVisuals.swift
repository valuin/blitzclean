import SwiftUI

/// A symbol in a flat square, for things that have no icon of their own. Colored only when its tone needs
/// attention.
struct BlitzIconTile: View {
  let symbol: String
  let tone: BlitzStatusTone
  let size: CGFloat

  var body: some View {
    let alert = tone == .warning || tone == .critical
    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(BlitzUI.controlFill)
      .overlay {
        Image(systemName: symbol).font(.system(size: size * 0.46))
          .foregroundStyle(alert ? tone.color : BlitzUI.supportingText)
      }
      .frame(width: size, height: size)
      .accessibilityHidden(true)
  }
}

/// A thin rounded bar split into colored parts; the rest of the track stays empty.
struct SegmentedBar: View {
  struct Segment: Identifiable {
    let id: String
    let color: Color
    let fraction: Double
  }

  let segments: [Segment]
  let height: CGFloat

  var body: some View {
    GeometryReader { geometry in
      HStack(spacing: 2) {
        ForEach(segments) { segment in
          Rectangle().fill(segment.color)
            .frame(width: max(2, geometry.size.width * min(1, max(0, segment.fraction))))
        }
        Spacer(minLength: 0)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(BlitzUI.selectedFill)
      .clipShape(RoundedRectangle(cornerRadius: min(4, height / 2), style: .continuous))
    }.frame(height: height)
  }
}

/// The name of a group of rows.
struct BlitzGroupLabel: View {
  let title: String

  var body: some View {
    Text(title).font(BlitzType.label).foregroundStyle(BlitzUI.secondaryText)
      .accessibilityAddTraits(.isHeader)
  }
}
