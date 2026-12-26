import AppKit
import SwiftUI

enum AppBrand {
  static var name: String { isDevelopmentBuild ? "BlitzClean Dev" : "BlitzClean" }
  static var version: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
      ?? "Development"
  }
  static let accent = BlitzUI.mint
  static let bundleIdentifier = "com.blitzreels.BlitzClean"
  /// The local build installed beside the released app by `./scripts/install-dev.sh`.
  static let developmentBundleIdentifier = "com.blitzreels.BlitzClean.dev"
  static let isDevelopmentBuild = Bundle.main.bundleIdentifier == developmentBundleIdentifier
  /// The released app or the dev build, as opposed to tests or `swift run`.
  static let isInstalledApp = isDevelopmentBuild || Bundle.main.bundleIdentifier == bundleIdentifier

  /// Any copy of BlitzClean, released, dev or emergency helper. They never stop or revive each other.
  static func isBlitzClean(_ identifier: String?) -> Bool {
    identifier?.hasPrefix(bundleIdentifier) == true
  }
  @MainActor static let icon = resourceImage("AppIcon.icns")
  @MainActor static let makerWordmark = resourceImage("BlitzReelsWordmark.png")
  static let repositoryURL = URL(string: "https://github.com/blitzreels/blitzclean")!

  /// Other products by BlitzReels, linked from Settings and the menu bar panel.
  static let family: [FamilyApp] = [
    .init(name: "BlitzRecorder", url: URL(string: "https://blitzrecorder.com")!),
    .init(name: "BlitzReels", url: URL(string: "https://blitzreels.com")!),
  ]

  /// An image bundled in the app's Resources; absent when running outside the app bundle.
  @MainActor static func resourceImage(_ file: String) -> NSImage? {
    let name = (file as NSString).deletingPathExtension
    let ext = (file as NSString).pathExtension
    return Bundle.main.url(forResource: name, withExtension: ext).flatMap(NSImage.init(contentsOf:))
  }
}

struct FamilyApp: Identifiable {
  let name: String
  let url: URL

  var id: String { name }
}

struct BrandMark: View {
  var body: some View {
    Group {
      if let icon = AppBrand.icon {
        Image(nsImage: icon).resizable().scaledToFit()
      } else {
        fallback
      }
    }
    .frame(width: 40, height: 40)
    .accessibilityLabel(AppBrand.name)
  }

  private var fallback: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 10).fill(BlitzUI.sidebarBackground)
      Image(systemName: "bolt.fill")
        .font(.system(size: 22, weight: .semibold))
        .foregroundStyle(AppBrand.accent)
    }
  }
}
