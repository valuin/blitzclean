import SwiftUI

/// The inline review text for one or more removals, stating exactly what goes and what stays.
struct DriveConfirmation {
  let title: String
  let message: String
  let confirmTitle: String

  init(_ units: [DriveUnit]) {
    let bytes = units.reduce(0) { $0 + $1.bytes }
    let size = ByteText.full(bytes)
    guard units.count == 1, let unit = units.first else {
      let list = units.map { "\($0.title) · \(ByteText.full($0.bytes))" }.joined(separator: "\n")
      if units.allSatisfy({ $0.removal == .deleteContents }) {
        title = "Delete \(units.count) caches?"
        message =
          list
          + "\n\nUp to \(size) is permanently deleted. Apps and tools rebuild these when needed. "
          + "Items an app has open or used recently are kept."
      } else {
        title = "Delete \(units.count) items?"
        message =
          list + "\n\nUp to \(size) is permanently deleted. "
          + "Versions Xcode no longer lists need free space about their own size to be removed."
      }
      confirmTitle = "Delete \(size)"
      return
    }
    let paths = unit.paths.joined(separator: "\n")
    switch unit.removal {
    case .emptyTrash:
      title = "Empty the Trash?"
      message = "\(size) is permanently deleted. This cannot be undone."
      confirmTitle = "Empty Trash"
    case .simulators:
      title = "Delete simulator devices?"
      message =
        "Every simulated device is deleted with the apps and data installed on it (up to \(size)). "
        + "Running simulators are shut down first. Xcode creates new devices when you need them, "
        + "and iOS versions stay installed."
      confirmTitle = "Delete devices"
    case .simulatorRuntime:
      title = "Delete \(unit.title)?"
      message =
        "\(size) is permanently deleted, with the simulated devices that use this version. "
        + "Running ones are shut down first. Xcode downloads it again if you need it. "
        + "Versions Xcode no longer lists need free space about their own size to be removed."
      confirmTitle = "Delete \(size)"
    case .uninstall:
      title = "Move \(unit.title) to Trash?"
      message =
        "\(paths)\n\nThe app goes to the Trash; empty it to free \(size). Its settings stay in App data."
      confirmTitle = "Move to Trash"
    case .deleteFolder:
      title = "Delete leftover app data?"
      message =
        "\(paths)\n\nThe app that created this is no longer installed. \(size) is permanently deleted."
      confirmTitle = "Delete \(size)"
    default:
      let age =
        unit.minimumAge >= 86_400
        ? " or used in the last day"
        : unit.minimumAge >= 6 * 3_600
          ? " or used in the last 6 hours" : unit.minimumAge > 0 ? " or used in the last hour" : ""
      title = "Delete \(unit.title)?"
      message =
        "\(paths)\n\nUp to \(size) is permanently deleted. \(unit.detail). Items an app has open\(age) are kept."
      confirmTitle = "Delete \(size)"
    }
  }
}

extension DriveGroup {
  /// The group's share of the drive bar. Muted hues of similar lightness, so the bar reads as one chart
  /// and no group looks like an alert; Trash and system data stay gray.
  var color: Color {
    switch self {
    case .personal: Color(red: 0.42, green: 0.60, blue: 0.94)
    case .home: Color(red: 0.56, green: 0.52, blue: 0.90)
    case .caches: Color(red: 0.42, green: 0.76, blue: 0.68)
    case .simulators: Color(red: 0.40, green: 0.70, blue: 0.84)
    case .ai: Color(red: 0.84, green: 0.62, blue: 0.46)
    case .containers: Color(red: 0.66, green: 0.56, blue: 0.84)
    case .apps: Color(red: 0.80, green: 0.72, blue: 0.50)
    case .messages: Color(red: 0.78, green: 0.56, blue: 0.66)
    case .appData: Color(white: 0.56)
    case .trash: Color(white: 0.42)
    case .system: Color(white: 0.28)
    }
  }
}

/// Remembers whether a storage path is a folder, so rows avoid a file-system call per render.
@MainActor
enum DirectoryCheck {
  private static var cache: [String: Bool] = [:]

  static func isDirectory(_ path: String) -> Bool {
    if let known = cache[path] { return known }
    let value =
      (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory
      == true
    if cache.count > 4_000 { cache.removeAll() }
    cache[path] = value
    return value
  }
}
