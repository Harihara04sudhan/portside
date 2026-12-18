import Darwin
import Foundation
import PortCore
import PortProbe

let usage = """
usage: portside [port | words] [--exposed] [--json] [--no-color]
       portside stop <port> [--force]

  portside              every listening TCP port, riskiest first
  portside 3000         who is on port 3000
  portside vite         filter by framework, process, project or path
  portside --exposed    only ports reachable from the network; exits 1 if any is a warning or worse
  portside --json       machine-readable output
  portside stop 3000    send SIGTERM to the process on port 3000 (--force sends SIGKILL)

Exit codes: 0 fine, 1 something reachable from the network needs a look, 2 usage or stop error.
"""

var arguments = Array(CommandLine.arguments.dropFirst())
@MainActor func flag(_ name: String) -> Bool {
    guard let index = arguments.firstIndex(of: name) else { return false }
    arguments.remove(at: index)
    return true
}

if flag("--help") || flag("-h") {
    print(usage)
    exit(0)
}
let json = flag("--json")
let exposedOnly = flag("--exposed")
let force = flag("--force")
let color = !flag("--no-color") && isatty(STDOUT_FILENO) == 1 && ProcessInfo.processInfo.environment["NO_COLOR"] == nil
let home = FileManager.default.homeDirectoryForCurrentUser.path

@MainActor func paint(_ text: String, _ code: String) -> String { color ? "\u{1B}[\(code)m\(text)\u{1B}[0m" : text }
@MainActor func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("portside: \(message)\n".utf8))
    exit(2)
}

if arguments.first == "stop" {
    guard arguments.count == 2, let port = UInt16(arguments[1].trimmingCharacters(in: CharacterSet(charactersIn: ":"))) else {
        fail("stop needs one port number")
    }
    let holders = Probe.listeners().filter { $0.port == port }
    guard !holders.isEmpty else { fail("nothing is listening on port \(port)") }
    var failed = false
    for listener in Dictionary(grouping: holders, by: \.pid).values.compactMap(\.first) {
        let what = "\(listener.label) (pid \(listener.pid))"
        switch Probe.stop(listener, force: force) {
        case .signalled: print("sent \(force ? "SIGKILL" : "SIGTERM") to \(what)")
        case .gone: print("\(what) had already exited")
        case .replaced: print("pid \(listener.pid) now belongs to another process; nothing sent"); failed = true
        case .notPermitted: print("not allowed to stop \(what): it belongs to another user"); failed = true
        case .failed(let code): print("could not stop \(what): \(String(cString: strerror(code)))"); failed = true
        }
    }
    exit(failed ? 2 : 0)
}

var listeners = Probe.listeners()
if exposedOnly { listeners = listeners.filter { $0.scope.isExposed } }
let query = arguments.joined(separator: " ")
listeners = Query.filter(listeners, query, portPrefix: false)
let attention = listeners.contains { $0.scope.isExposed && $0.risk >= .warning }

if json {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(listeners)
    print(String(decoding: data, as: UTF8.self))
    exit(exposedOnly && attention ? 1 : 0)
}

if listeners.isEmpty {
    if let port = UInt16(query) { print("Port \(port) is free.") }
    else if exposedOnly { print("Nothing is reachable from the network.") }
    else { print("Nothing matches.") }
    exit(0)
}

@MainActor func riskMark(_ listener: Listener) -> String {
    switch listener.risk {
    case .high: paint("HIGH", "1;31")
    case .warning: paint("WARN", "33")
    case .notice: paint("note", "2")
    case .none: paint("ok", "2")
    }
}

@MainActor func pad(_ text: String, _ width: Int) -> String {
    text.count >= width ? String(text.prefix(width - 1)) + "\u{2026}" : text + String(repeating: " ", count: width - text.count)
}

let header = [pad("PORT", 7), pad("REACH", 15), pad("RISK", 6), pad("WHAT", 22), pad("PROJECT", 22), pad("PID", 8), "UP"].joined()
print(paint(header, "2"))
for listener in listeners {
    let reach = Format.scope(listener.scope)
    let project = listener.project.map { $0.name } ?? (listener.kind == .devServer ? "-" : "")
    let riskText = riskMark(listener)
    let riskPad = String(repeating: " ", count: listener.risk == .none ? 4 : 2)
    let row = pad(String(listener.port), 7)
        + (listener.scope.isExposed ? paint(pad(reach, 15), "33") : pad(reach, 15))
        + riskText + riskPad
        + pad(listener.label, 22)
        + pad(project, 22)
        + pad(String(listener.pid), 8)
        + (Format.uptime(since: listener.process?.startDate) ?? "")
    print(row)
}

// Details for anything that needs a look. macOS notices only get a count unless asked for.
let detailed = listeners.filter { $0.scope.isExposed && ($0.risk >= .warning || (exposedOnly && $0.risk >= .notice)) }
let quiet = listeners.filter { $0.scope.isExposed && $0.risk == .notice }.count
if !detailed.isEmpty {
    print("")
    for listener in detailed {
        let title = "\(listener.label) on \(listener.addresses.joined(separator: ", ")) port \(listener.port)"
        print(paint(title, listener.risk >= .warning ? "1" : "0"))
        if !listener.riskReason.isEmpty { print("  " + listener.riskReason) }
        if let fix = listener.fix { print("  " + paint("What to do: ", "2") + fix) }
    }
}
if !exposedOnly && quiet > 0 {
    print("")
    print(paint("\(quiet) more \(quiet == 1 ? "port is" : "ports are") reachable from the network but expected (macOS and app services). portside --exposed shows them.", "2"))
}
exit(exposedOnly && attention ? 1 : 0)
