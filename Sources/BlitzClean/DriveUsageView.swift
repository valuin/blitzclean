import SwiftUI

/// What fills the startup drive, grouped, with the other drives below. The selected row's details say
/// what it is and how to get the space back.
struct DriveUsageView<Header: View>: View {
  @ObservedObject var model: DriveBreakdownModel
  @ObservedObject var inventory: ConnectedDrivesModel
  @ViewBuilder let header: () -> Header
  let onDrive: (DriveDestination) -> Void
  let onBrowse: (String) -> Void
  let onCleanup: (StorageCleanupRoute) -> Void
  @State var selection = DriveUsage.startupID
  @State var expanded: Set<DriveGroup> = []
  @State private var pending: [DriveUnit] = []
  @State private var showsOtherVolumes = false

  private var startup: StorageDrive? { inventory.drives.first { $0.path == "/" } }

  private var otherDrives: [StorageDrive] {
    inventory.drives.filter { $0.path != "/" && (showsOtherVolumes || $0.browsable) }
  }

  private var hiddenVolumes: Int {
    inventory.drives.count { $0.path != "/" && !$0.browsable }
  }

  var body: some View {
    let bands = DriveUsage.bands(model.breakdown, rank: model.rank)
    let ids = rowIDs(bands)
    let selected = ids.contains(selection) ? selection : DriveUsage.startupID
    BlitzListDetail {
      VStack(spacing: 0) {
        header()
        ScrollView {
          LazyVStack(spacing: 0) {
            startupRow(bands, isSelected: selected == DriveUsage.startupID)
              .id(DriveUsage.startupID)
            ForEach(bands) { band in
              groupRow(band, isSelected: selected == band.id)
              if expanded.contains(band.group) {
                ForEach(band.units) { unit in unitRow(unit, isSelected: selected == unit.id) }
              }
            }
            if bands.isEmpty {
              BlitzEmptyRow(text: "Measuring the drive…", isLoading: true)
            }
            drives(selected)
          }.padding(.horizontal, 8).padding(.bottom, 12)
        }
        .blitzArrowKeys(ids, selected: selected) { selection = $0 }
      }
    } detail: {
      detail(selected, bands: bands)
    }
    .overlay(alignment: .bottom) { confirmation }
    .task { model.scanIfNeeded() }
  }

  private func rowIDs(_ bands: [DriveUsage.Band]) -> [String] {
    [DriveUsage.startupID]
      + bands.flatMap { band in
        [band.id] + (expanded.contains(band.group) ? band.units.map(\.id) : [])
      } + otherDrives.map { DriveUsage.driveID($0) }
  }

  // MARK: List

  private func startupRow(_ bands: [DriveUsage.Band], isSelected: Bool) -> some View {
    VStack(spacing: 0) {
      BlitzListRow(
        title: startup?.name ?? "Startup disk", isSelected: isSelected,
        select: { selection = DriveUsage.startupID }
      ) {
        BlitzIconTile(symbol: "internaldrive", tone: .muted, size: 24)
      } trailing: {
        if let capacity = model.breakdown?.capacity {
          BlitzColumn(text: "\(ByteText.full(capacity.available)) free", width: 120)
        }
      }
      if let capacity = model.breakdown?.capacity {
        SegmentedBar(
          segments: bands.map {
            .init(
              id: $0.id, color: $0.group.color,
              fraction: capacity.total == 0 ? 0 : Double($0.bytes) / Double(capacity.total))
          }, height: 10
        ).padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 14)
          .accessibilityHidden(true)
      }
    }
  }

  private func groupRow(_ band: DriveUsage.Band, isSelected: Bool) -> some View {
    let isExpanded = expanded.contains(band.group)
    return BlitzListRow(
      title: band.group.title, isSelected: isSelected,
      select: {
        selection = band.id
        if isExpanded { expanded.remove(band.group) } else { expanded.insert(band.group) }
      }
    ) {
      RoundedRectangle(cornerRadius: 2).fill(band.group.color).frame(width: 10, height: 10)
    } trailing: {
      BlitzColumn(text: ByteText.full(band.bytes), width: 90)
      Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
        .foregroundStyle(BlitzUI.tertiaryText).rotationEffect(.degrees(isExpanded ? 90 : 0))
        .frame(width: 12)
    }.accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
  }

  private func unitRow(_ unit: DriveUnit, isSelected: Bool) -> some View {
    BlitzListRow(title: unit.title, isSelected: isSelected, indent: 24) {
      selection = unit.id
    } leading: {
      DriveUnitIcon(unit: unit, size: 20)
    } trailing: {
      if model.busyID == unit.id { ProgressView().controlSize(.small) }
      BlitzColumn(text: DriveUsage.size(unit), width: 90)
      Color.clear.frame(width: 12, height: 1)
    }
  }

  @ViewBuilder private func drives(_ selected: String) -> some View {
    if !otherDrives.isEmpty || hiddenVolumes > 0 {
      BlitzGroupLabel(title: "Other drives").frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.top, 20).padding(.bottom, 6)
    }
    ForEach(otherDrives) { drive in
      let id = DriveUsage.driveID(drive)
      BlitzListRow(title: drive.name, isSelected: selected == id, select: { selection = id }) {
        BlitzIconTile(
          symbol: drive.internalDisk ? "internaldrive" : "externaldrive", tone: .muted, size: 24)
      } trailing: {
        BlitzColumn(
          text: drive.usedBytes == nil ? "—" : "\(ByteText.capacity(drive.available)) free",
          width: 120)
        Color.clear.frame(width: 12, height: 1)
      }.id(id)
    }
    if hiddenVolumes > 0 {
      Button(showsOtherVolumes ? "Hide system volumes" : "Show \(hiddenVolumes) system volumes") {
        showsOtherVolumes.toggle()
      }.blitzButton(.quiet).controlSize(.small)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
    }
  }

  // MARK: Details

  @ViewBuilder private func detail(_ selected: String, bands: [DriveUsage.Band]) -> some View {
    VStack(alignment: .leading, spacing: 18) {
      if let drive = otherDrives.first(where: { DriveUsage.driveID($0) == selected }) {
        OtherDriveDetail(drive: drive, open: onDrive)
      } else if let band = bands.first(where: { $0.id == selected }) {
        groupDetail(band)
      } else if let unit = bands.lazy.flatMap(\.units).first(where: { $0.id == selected }) {
        unitDetail(unit)
      } else {
        startupDetail
      }
      if let message = model.message { BlitzStatusLine(text: message.text, tone: message.tone) }
    }
  }

  @ViewBuilder private var startupDetail: some View {
    let capacity = model.breakdown?.capacity
    BlitzDetailHeader(
      title: startup?.name ?? "Startup disk",
      status: capacity.map { "\(ByteText.full($0.available)) free" },
      tone: capacity.map {
        BlitzStatusTone.forDisk(.init(available: $0.available, total: $0.total))
      }
        ?? .muted
    ) { BlitzIconTile(symbol: "internaldrive", tone: .muted, size: 40) }
    if let capacity {
      BlitzFacts([
        ("Used", ByteText.full(capacity.used)),
        ("Capacity", ByteText.full(capacity.total)),
        (
          "macOS can free",
          capacity.purgeable > 1_000_000_000 ? ByteText.full(capacity.purgeable) : nil
        ),
        (
          "Measured",
          model.isScanning
            ? nil : model.breakdown?.scannedAt.formatted(.relative(presentation: .named))
        ),
        ("Files checked", model.isScanning ? model.visited.formatted() : nil),
      ])
    }
    VStack(spacing: 8) {
      if let startup {
        BlitzDetailButton(title: "Browse folders") {
          onDrive(.init(drive: startup, action: .browse))
        }
        BlitzDetailButton(title: "Find largest files") {
          onDrive(.init(drive: startup, action: .largestFiles))
        }
      }
      if model.isScanning {
        BlitzDetailButton(title: "Stop measuring") { model.cancelScan() }
      } else {
        BlitzDetailButton(title: "Measure again") { model.scan() }.disabled(model.busyID != nil)
      }
    }
  }

  @ViewBuilder private func groupDetail(_ band: DriveUsage.Band) -> some View {
    let deletable = band.units.filter { $0.removal == .deleteContents }
    BlitzDetailHeader(
      title: band.group.title, status: ByteText.full(band.bytes), tone: .muted
    ) { BlitzIconTile(symbol: band.group.symbol, tone: .muted, size: 40) }
    BlitzDetailNote(band.group.detail + ".")
    if band.group == .caches, deletable.count > 1 {
      BlitzDetailButton(title: "Delete all caches…", emphasis: .accent) { pending = deletable }
        .disabled(isLocked)
    }
  }

  @ViewBuilder private func unitDetail(_ unit: DriveUnit) -> some View {
    BlitzDetailHeader(title: unit.title, status: DriveUsage.size(unit), tone: .muted) {
      DriveUnitIcon(unit: unit, size: 40)
    }
    BlitzDetailNote(unit.detail + ".")
    BlitzFacts([
      ("Location", unit.paths.count == 1 ? HomePath.short(unit.paths[0]) : nil),
      ("Folders", unit.folders > 1 ? unit.folders.formatted() : nil),
    ])
    if unit.partial {
      BlitzDetailNote(
        "This is a minimum. macOS hides some of these folders until you allow Full Disk Access in Settings."
      )
    }
    VStack(spacing: 8) {
      removal(unit)
      if let folder = unit.paths.first(where: { DirectoryCheck.isDirectory($0) }) {
        if unit.removal != .none {
          BlitzDetailButton(title: "Browse files") { onBrowse(folder) }
        }
      }
      if let path = unit.paths.first {
        BlitzDetailButton(title: "Show in Finder") { Finder.reveal(path) }
      }
    }
  }

  private var isLocked: Bool { model.busyID != nil || model.isScanning }

  @ViewBuilder private func removal(_ unit: DriveUnit) -> some View {
    let title: String? =
      switch unit.removal {
      case .deleteContents, .deleteFolder, .simulatorRuntime: "Delete…"
      case .emptyTrash: "Empty Trash…"
      case .simulators: "Delete all devices…"
      case .uninstall: "Move to Trash…"
      case .projects, .docker, .browse, .reveal, .none: nil
      }
    if let title {
      BlitzDetailButton(title: title, emphasis: .accent, isBusy: model.busyID == unit.id) {
        pending = [unit]
      }.disabled(isLocked || unit.bytes < 1_000_000)
      if model.isScanning {
        BlitzDetailNote("Available when the drive has been measured.")
      }
    } else if unit.removal == .projects {
      BlitzDetailButton(title: "Choose what to delete", emphasis: .accent) {
        onCleanup(.init(focus: .projects, path: nil))
      }
    } else if unit.removal == .docker {
      BlitzDetailButton(title: "Clean up Docker", emphasis: .accent) {
        onCleanup(.init(focus: .docker, path: nil))
      }
    }
  }

  @ViewBuilder private var confirmation: some View {
    if !pending.isEmpty {
      let review = DriveConfirmation(pending)
      BlitzConfirmation(
        title: review.title, message: review.message, confirmTitle: review.confirmTitle,
        onConfirm: {
          model.remove(pending)
          pending = []
        }, onCancel: { pending = [] })
    }
  }
}

/// Rows of the usage list, in the order of the last complete scan; sizes update without reshuffling.
enum DriveUsage {
  struct Band: Identifiable {
    let group: DriveGroup
    let bytes: UInt64
    let units: [DriveUnit]
    var id: String { "group:" + group.rawValue }
  }

  static let startupID = "drive:/"

  static func driveID(_ drive: StorageDrive) -> String { "drive:" + drive.path }

  static func size(_ unit: DriveUnit) -> String {
    (unit.partial ? "≥ " : "") + ByteText.full(unit.bytes)
  }

  static func bands(_ breakdown: DriveBreakdown?, rank: [String: Int]) -> [Band] {
    guard let breakdown else { return [] }
    let last = Int.max
    return DriveGroup.allCases.compactMap { group -> Band? in
      let units = breakdown.units
        .filter { $0.group == group && ($0.bytes >= 1_000_000 || rank[$0.id] != nil) }
        .sorted { (rank[$0.id] ?? last, $1.bytes) < (rank[$1.id] ?? last, $0.bytes) }
      let bytes = units.reduce(0) { $0 + $1.bytes }
      return units.isEmpty ? nil : Band(group: group, bytes: bytes, units: units)
    }.sorted { left, right in
      if (left.group == .system) != (right.group == .system) { return right.group == .system }
      return (rank[left.id] ?? last, right.bytes) < (rank[right.id] ?? last, left.bytes)
    }
  }
}

/// Paths under the home folder start with ~, as Finder and Terminal show them.
enum HomePath {
  static func short(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }
}

private struct DriveUnitIcon: View {
  let unit: DriveUnit
  let size: CGFloat

  var body: some View {
    if let path = unit.paths.first {
      ApplicationIcon(source: .storage(path), size: size, fallback: unit.group.symbol)
    } else {
      BlitzIconTile(symbol: unit.group.symbol, tone: .muted, size: size)
    }
  }
}

private struct OtherDriveDetail: View {
  let drive: StorageDrive
  let open: (DriveDestination) -> Void

  var body: some View {
    BlitzDetailHeader(
      title: drive.name,
      status: drive.usedBytes == nil
        ? "macOS does not report its size" : "\(ByteText.capacity(drive.available)) free",
      tone: .muted
    ) {
      BlitzIconTile(
        symbol: drive.internalDisk ? "internaldrive" : "externaldrive", tone: .muted, size: 40)
    }
    BlitzFacts([
      ("Used", drive.usedBytes.map(ByteText.capacity)),
      ("Capacity", drive.total > 0 ? ByteText.capacity(drive.total) : nil),
      ("Location", drive.path),
    ])
    VStack(spacing: 8) {
      BlitzDetailButton(title: "See what uses space", emphasis: .accent) {
        open(.init(drive: drive, action: .breakdown))
      }
      BlitzDetailButton(title: "Browse folders") { open(.init(drive: drive, action: .browse)) }
      BlitzDetailButton(title: "Find largest files") {
        open(.init(drive: drive, action: .largestFiles))
      }
    }
  }
}
