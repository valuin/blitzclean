import Darwin
import Foundation

/// The one way BlitzClean lists processes: a native read of the kernel's table, with no `ps` to start.
/// The brake, the project scan and process trees all read it, so every feature sees the same processes.
enum NativeProcessList {
  struct Row: Equatable, Sendable {
    let pid: Int32
    let parent: Int32
    let uid: uid_t
    let startSeconds: UInt64
    let startMicroseconds: UInt64
    let state: UInt32
    /// The kernel's short name, which changes on exec while the PID and start time stay.
    let command: String
    let terminal: UInt32

    var start: UInt64 { startSeconds &* 1_000_000 &+ startMicroseconds }
  }

  struct Filter {
    /// Only this user's processes; nil reads everyone's.
    let owner: uid_t?
  }

  static func rows(_ filter: Filter) -> [Row] {
    let capacity = max(1_024, Int(proc_listallpids(nil, 0)) + 256)
    var ids = [Int32](repeating: 0, count: capacity)
    let count = ids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
    return ids.prefix(max(0, min(Int(count), capacity))).compactMap { pid in
      guard pid > 1 else { return nil }
      var info = proc_bsdinfo()
      let size = MemoryLayout<proc_bsdinfo>.stride
      let read = withUnsafeMutablePointer(to: &info) {
        proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, $0, Int32(size))
      }
      guard read == size, info.pbi_status != SZOMB,
        filter.owner.map({ info.pbi_uid == $0 }) ?? true
      else { return nil }
      let command = withUnsafeBytes(of: info.pbi_name) { bytes in
        String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
      }
      return Row(
        pid: pid, parent: Int32(info.pbi_ppid), uid: info.pbi_uid,
        startSeconds: info.pbi_start_tvsec, startMicroseconds: info.pbi_start_tvusec,
        state: info.pbi_status, command: command, terminal: info.e_tdev)
    }
  }
}

/// Reads TCP listeners for the processes in this snapshot. Socket rights can live in
/// Mach fileports as well as the ordinary descriptor table.
enum ProcessListeners {
  static func read(_ processIDs: [Int32]) -> [Int32: [Int]]? {
    var files = [proc_fdinfo](repeating: .init(), count: 256)
    var rights = [proc_fileportinfo](repeating: .init(), count: 32)
    var listeners: [Int32: [Int]] = [:]
    var info = socket_fdinfo()
    let size = Int32(MemoryLayout<socket_fdinfo>.stride)
    for pid in processIDs {
      guard let descriptors = entries(pid, PROC_PIDLISTFDS, into: &files),
        let fileports = entries(pid, PROC_PIDLISTFILEPORTS, into: &rights)
      else { return nil }
      var ports: Set<Int> = []
      for descriptor in descriptors where descriptor.proc_fdtype == PROX_FDTYPE_SOCKET {
        guard
          proc_pidfdinfo(pid, descriptor.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size
        else { return nil }
        if let port = listeningPort(info.psi) { ports.insert(port) }
      }
      for right in fileports where right.proc_fdtype == PROX_FDTYPE_SOCKET {
        guard
          proc_pidfileportinfo(pid, right.proc_fileport, PROC_PIDFILEPORTSOCKETINFO, &info, size)
            == size
        else { return nil }
        if let port = listeningPort(info.psi) { ports.insert(port) }
      }
      if !ports.isEmpty { listeners[pid] = ports.sorted() }
    }
    return listeners
  }

  private static func listeningPort(_ socket: socket_info) -> Int? {
    guard socket.soi_kind == SOCKINFO_TCP,
      socket.soi_family == AF_INET || socket.soi_family == AF_INET6,
      socket.soi_proto.pri_tcp.tcpsi_state == TSI_S_LISTEN
    else { return nil }
    let port = socket.soi_proto.pri_tcp.tcpsi_ini.insi_lport
    return Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: port)))
  }

  private static func entries<Entry>(
    _ pid: Int32, _ flavor: Int32, into buffer: inout [Entry]
  ) -> ArraySlice<Entry>? {
    let stride = MemoryLayout<Entry>.stride
    while true {
      let (bytes, error) = buffer.withUnsafeMutableBytes {
        errno = 0
        let bytes = proc_pidinfo(pid, flavor, 0, $0.baseAddress, Int32($0.count))
        return (bytes, errno)
      }
      if bytes <= 0 && error == ESRCH { return [] }
      guard bytes > 0 || (bytes == 0 && error == 0), Int(bytes).isMultiple(of: stride) else {
        return nil
      }
      let count = Int(bytes) / stride
      if count < buffer.count { return buffer.prefix(count) }
      // A full buffer might be truncated. Never silently omit a listener.
      guard buffer.count * stride < ProcessCommands.listeningPorts.maximumBytes else { return nil }
      buffer += buffer
    }
  }
}

enum ProcessArguments {
  /// Arguments as `ps` shows them, including titles a program sets for itself. Most fit in 16 KB, so
  /// only a few processes pay for the larger buffer.
  static func read(_ processID: Int32) -> [String] {
    for size in [16_384, 1_024 * 1_024] {
      var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, processID]
      var length = size
      var data = Data(count: size)
      let result = data.withUnsafeMutableBytes { buffer in
        sysctl(&mib, UInt32(mib.count), buffer.baseAddress, &length, nil, 0)
      }
      if result == 0, length > MemoryLayout<Int32>.size {
        return AIThreadNames.arguments(Data(data.prefix(length)))
      }
      if errno != ENOMEM && errno != EINVAL { return [] }
    }
    return []
  }
}

/// macOS reports CPU and memory for a process together. Take a new reading for each caller.
struct ProcessUsage: Sendable {
  /// Mach time, distinct from the BSD start time in NativeProcessList.Row.
  let start: UInt64
  let ticks: UInt64
  let resident: UInt64
  let footprint: UInt64

  static func read(_ pid: Int32) -> Self? {
    var info = rusage_info_v4()
    let status = withUnsafeMutablePointer(to: &info) {
      proc_pid_rusage(
        pid, RUSAGE_INFO_V4,
        UnsafeMutableRawPointer($0).assumingMemoryBound(to: Optional<UnsafeMutableRawPointer>.self))
    }
    guard status == 0 else { return nil }
    return Self(
      start: info.ri_proc_start_abstime, ticks: info.ri_user_time &+ info.ri_system_time,
      resident: info.ri_resident_size, footprint: info.ri_phys_footprint)
  }
}

/// One usage read per process supplies CPU, resident size and physical footprint for this user's
/// other processes. Commands are reused only for the same PID and start time.
/// CPU is the share used since the previous read, so the first read reports 0.
final class NativeProcessRecords: @unchecked Sendable {
  static let shared = NativeProcessRecords()

  private struct Key: Hashable {
    let pid: Int32
    let start: UInt64
  }

  private let lock = NSLock()
  private var previous: [Key: UInt64] = [:]
  private var previousDate: Date?
  private var commands: [Key: ProcessInvocation] = [:]
  /// `devname` looks the device up in /dev on every call; a Mac has a handful of terminals.
  private var terminals: [UInt32: String?] = [:]
  private let nanosecondsPerTick = CPUProcessReader.nanosecondsPerTick ?? 1

  func read() -> (records: [RawProcessRecord], footprints: [Int32: UInt64]) {
    lock.lock()
    defer { lock.unlock() }
    let now = Date.now
    let seconds = previousDate.map { now.timeIntervalSince($0) } ?? 0
    var ticks: [Key: UInt64] = [:]
    var retained: [Key: ProcessInvocation] = [:]
    var footprints: [Int32: UInt64] = [:]
    let ownPID = getpid()
    let records = NativeProcessList.rows(.init(owner: getuid())).compactMap {
      row -> RawProcessRecord? in
      guard row.pid != ownPID else { return nil }
      let key = Key(pid: row.pid, start: row.start)
      guard let usage = ProcessUsage.read(row.pid) else { return nil }
      footprints[row.pid] = usage.footprint
      let used = usage.ticks
      ticks[key] = used
      var cpu = 0.0
      if seconds > 0, let old = previous[key], used >= old {
        cpu = Double(used - old) * nanosecondsPerTick / (seconds * 1_000_000_000) * 100
      }
      let age = now.timeIntervalSince1970 - Double(row.startSeconds)
      let command =
        commands[key]
        ?? {
          let read = ProcessArguments.read(row.pid).joined(separator: " ")
          return ProcessInvocation(read.isEmpty ? row.command : read)
        }()
      if age >= 30 { retained[key] = command }
      return RawProcessRecord(
        processID: row.pid, parentProcessID: row.parent, userID: Int(row.uid),
        cpuPercent: (cpu * 10).rounded() / 10, residentKilobytes: usage.resident / 1_024,
        terminal: terminal(row.terminal), command: command)
    }
    previous = ticks
    previousDate = now
    if terminals.count > 256 { terminals.removeAll() }
    commands = retained
    return (records, footprints)
  }

  private func terminal(_ device: UInt32) -> String? {
    if let known = terminals[device] { return known }
    let name = Self.terminal(device)
    terminals[device] = .some(name)
    return name
  }

  /// `ps` tty: `ttys003`, or nil for a process with no terminal.
  static func terminal(_ device: UInt32) -> String? {
    guard device != UInt32(bitPattern: -1), device != 0,
      let name = devname(dev_t(bitPattern: device), S_IFCHR)
    else { return nil }
    return String(cString: name)
  }
}
