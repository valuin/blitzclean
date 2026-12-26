import AppKit
import SwiftUI
import Testing

@testable import BlitzClean

@MainActor
struct BlitzGaugeFillTests {
  @Test func meterEasesFromItsLastShare() throws {
    let view = BlitzMeterFillView()
    view.frame = CGRect(x: 0, y: 0, width: 100, height: 4)
    let fill = try #require(view.layer?.sublayers?.first)
    view.show(.init(fraction: 0.5, color: .white), animated: true)
    #expect(fill.bounds.width == 50)
    #expect(fill.animation(forKey: "bounds.size.width") == nil)

    view.show(.init(fraction: 0.8, color: .white), animated: true)
    #expect(fill.bounds.width == 80)
    #expect(fill.animation(forKey: "bounds.size.width") != nil)

    view.show(.init(fraction: 0, color: .white), animated: false)
    #expect(fill.opacity == 0)
    #expect(fill.animation(forKey: "bounds.size.width") == nil)
  }
}
