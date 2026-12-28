import Foundation

/// One observation of active working directories. A removal takes a new observation,
/// even if the same project was just listed in the scan.
struct NodeModulesSafety {
  private let directories: [(path: String, physical: String)]

  init(activeWorkingDirectories: Set<String>) {
    directories = activeWorkingDirectories.map { ($0, ReviewFile.canonicalPath($0) ?? $0) }
  }

  func evaluate(_ context: NodeModulesContext) -> StorageCleanupAvailability {
    let root = context.projectRootPath ?? context.cleanupTargetPath
    let physical = ReviewFile.canonicalPath(root) ?? root
    let prefix = root.hasSuffix("/") ? root : root + "/"
    let physicalPrefix = physical.hasSuffix("/") ? physical : physical + "/"
    let isActive = directories.contains { directory in
      directory.path == root || directory.path.hasPrefix(prefix)
        || directory.physical == physical || directory.physical.hasPrefix(physicalPrefix)
    }
    guard !isActive else {
      return .blocked("Project is in use")
    }

    if context.origin.isGenerated {
      return .ready
    }

    guard context.manifestPath != nil else {
      return .blocked("Missing package.json")
    }

    guard context.lockfilePath != nil else {
      return .blocked("No exact reinstall lock")
    }

    return .ready
  }
}
