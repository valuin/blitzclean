import AppKit
import Combine
import SwiftUI

@MainActor
final class ConnectedDrivesModel: ObservableObject {
  static let shared = ConnectedDrivesModel()

  @Published private(set) var drives: [StorageDrive] = []
  @Published private(set) var loaded = false
  private var subscriptions = Set<AnyCancellable>()
  private var loading = false
  private var pendingRefresh = false

  private init() {
    let center = NSWorkspace.shared.notificationCenter
    Publishers.MergeMany(
      [
        NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
        NSWorkspace.didRenameVolumeNotification,
      ].map { center.publisher(for: $0) }
    ).receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refresh() }
      .store(in: &subscriptions)
    Timer.publish(every: 60, on: .main, in: .common).autoconnect()
      .sink { [weak self] _ in self?.refresh() }.store(in: &subscriptions)
  }

  func refresh() {
    guard !loading else {
      pendingRefresh = true
      return
    }
    loading = true
    Task {
      repeat {
        pendingRefresh = false
        let mounted = await Task.detached(priority: .utility) {
          StorageDrives.mounted(includeAdditional: true)
        }.value
        if drives != mounted { drives = mounted }
        if !loaded { loaded = true }
      } while pendingRefresh
      loading = false
    }
  }
}

struct DriveDestination: Equatable {
  enum Action { case breakdown, browse, largestFiles }
  let drive: StorageDrive
  let action: Action
}

/// External and other drives in the menu bar panel; hidden when only the startup drive is connected.
struct TrayDrivesView: View {
  let open: (DriveDestination) -> Void
  @ObservedObject private var inventory = ConnectedDrivesModel.shared

  private var drives: [StorageDrive] {
    inventory.drives.filter { $0.browsable && $0.path != "/" }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      if !drives.isEmpty {
        Rectangle().fill(BlitzUI.separator).frame(height: 1).padding(.vertical, 8)
          .padding(.horizontal, -8)
        BlitzGroupLabel(title: "Other drives").padding(.horizontal, 12).padding(.bottom, 2)
        ForEach(drives.prefix(4)) { drive in
          Button {
            open(.init(drive: drive, action: .breakdown))
          } label: {
            HStack(spacing: 10) {
              BlitzIconTile(
                symbol: drive.internalDisk ? "internaldrive" : "externaldrive", tone: .muted,
                size: 20)
              Text(drive.name).foregroundStyle(BlitzUI.primaryText).lineLimit(1)
                .truncationMode(.middle)
              Spacer(minLength: 8)
              Text(
                drive.usedBytes == nil ? "—" : "\(ByteText.capacity(drive.available)) free"
              ).monospacedDigit().foregroundStyle(BlitzUI.secondaryText)
            }.font(BlitzType.callout).padding(.horizontal, 12).frame(height: 34)
              .contentShape(Rectangle())
          }.buttonStyle(BlitzRowButtonStyle(radius: 5)).help(drive.path)
        }
      }
    }.padding(.horizontal, 8).task { inventory.refresh() }
  }
}
