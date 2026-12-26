import Foundation

enum LeftoverAction {
  case quit([LeftoverProcess])
  case forceQuit(LeftoverProcess)

  var processes: [LeftoverProcess] {
    switch self {
    case .quit(let processes): processes
    case .forceQuit(let process): [process]
    }
  }

  var force: Bool {
    if case .forceQuit = self { return true }
    return false
  }

  var title: String {
    switch self {
    case .quit(let processes): "Quit \(processes.count) leftover processes?"
    case .forceQuit(let process): "Force quit \(process.title)?"
    }
  }

  var message: String {
    let memory = ByteText.full(processes.compactMap(\.memoryBytes).reduce(0, +))
    return switch self {
    case .quit(let processes):
      "The app or terminal that started them already closed. Each one is asked to quit and can still save its work. They are \(processes.map(\.title).joined(separator: ", ")) and hold \(memory)."
    case .forceQuit:
      "It ends immediately and cannot save its work. It holds \(memory)."
    }
  }

  var confirmTitle: String {
    force ? "Force Quit" : "Quit all"
  }
}
