import SwiftUI

// The moving part of the meters. Core Animation eases it to each new share outside the app, where a
// SwiftUI animation would lay out and redraw the whole window on every frame.

/// The filled part of a capsule meter; starts at its share and eases from there.
struct BlitzMeterFill: NSViewRepresentable {
  let fraction: Double
  let color: Color

  func makeNSView(context: Context) -> BlitzMeterFillView { BlitzMeterFillView() }

  func updateNSView(_ view: BlitzMeterFillView, context: Context) {
    view.show(self, animated: !context.transaction.disablesAnimations)
  }
}

final class BlitzMeterFillView: NSView {
  private let fill = CALayer()
  private var fraction: Double?

  init() {
    super.init(frame: .zero)
    wantsLayer = true
    fill.anchorPoint = .zero
    layer?.addSublayer(fill)
  }

  @available(*, unavailable) required init?(coder: NSCoder) {
    fatalError("init(coder:) is unavailable")
  }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  func show(_ style: BlitzMeterFill, animated: Bool) {
    let previous = fraction
    fraction = style.fraction
    CATransaction.withoutActions {
      fill.backgroundColor = NSColor(style.color).cgColor
      guard previous != style.fraction else { return }
      let spring =
        animated && previous != nil
        ? CASpringAnimation(perceptualDuration: 0.5, bounce: 0.1) : nil
      fill.ease("bounds.size.width", to: width, spring)
      fill.ease("opacity", to: style.fraction > 0 ? 1 : 0, spring)
    }
  }

  override func layout() {
    super.layout()
    CATransaction.withoutActions {
      fill.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
      fill.cornerRadius = bounds.height / 2
    }
  }

  /// A small share still shows as a dot.
  private var width: CGFloat { max(bounds.height, bounds.width * (fraction ?? 0)) }
}

extension CALayer {
  /// Moves from what is on screen to the new value, or jumps there without a spring.
  fileprivate func ease(_ key: String, to value: Any, _ spring: CASpringAnimation?) {
    let shown = (presentation() ?? self).value(forKeyPath: key)
    setValue(value, forKeyPath: key)
    removeAnimation(forKey: key)
    guard let spring = spring?.copy() as? CASpringAnimation else { return }
    spring.keyPath = key
    spring.fromValue = shown
    spring.duration = spring.settlingDuration
    add(spring, forKey: key)
  }
}

extension CATransaction {
  fileprivate static func withoutActions(_ change: () -> Void) {
    begin()
    setDisableActions(true)
    change()
    commit()
  }
}
