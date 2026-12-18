import Foundation

public enum Query {
    /// Filters by a port number or by words. A number matches ports that start with it, so
    /// typing `30` already narrows to 3000 and 3001. Words match the label, process, project or path.
    public static func filter(_ listeners: [Listener], _ query: String, portPrefix: Bool = true) -> [Listener] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ":"))
        guard !q.isEmpty else { return listeners }
        if q.allSatisfy(\.isNumber) {
            let exact = listeners.filter { String($0.port) == q }
            guard portPrefix else { return exact }
            let prefix = listeners.filter { String($0.port).hasPrefix(q) && String($0.port) != q }
            return exact + prefix
        }
        let words = q.split(separator: " ").map(String.init)
        return listeners.filter { listener in
            let haystack = [
                listener.label, listener.processName, listener.project?.name ?? "", listener.project?.path ?? "",
                listener.process?.executablePath ?? "", String(listener.pid),
            ].joined(separator: " ").lowercased()
            return words.allSatisfy { haystack.contains($0) }
        }
    }

    /// Listeners reachable from the network now that were not before, for notifications.
    /// Identity is pid, port and process start time, so a restarted server counts as new.
    public static func newlyExposed(previous: [Listener], current: [Listener]) -> [Listener] {
        let before = Set(previous.filter { $0.scope.isExposed }.map(identity))
        return current.filter { $0.scope.isExposed && $0.risk >= .warning && !before.contains(identity($0)) }
    }

    static func identity(_ listener: Listener) -> String {
        "\(listener.pid):\(listener.port):\(listener.process?.startMicros ?? 0)"
    }

    public struct Summary: Equatable, Sendable {
        public var total: Int
        public var exposed: Int
        public var risky: Int
        public var devServers: Int
    }

    public static func summary(_ listeners: [Listener]) -> Summary {
        Summary(
            total: listeners.count,
            exposed: listeners.filter { $0.scope.isExposed }.count,
            risky: listeners.filter { $0.risk >= .warning }.count,
            devServers: listeners.filter { $0.kind == .devServer }.count
        )
    }
}

public enum Format {
    public static func uptime(since start: Date?, now: Date = Date()) -> String? {
        guard let start else { return nil }
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        if seconds < 60 { return "\(seconds)s" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return minutes % 60 == 0 ? "\(hours)h" : "\(hours)h \(minutes % 60)m" }
        let days = hours / 24
        return hours % 24 == 0 ? "\(days)d" : "\(days)d \(hours % 24)h"
    }

    public static func bytes(_ value: UInt64?) -> String? {
        guard let value else { return nil }
        let mb = Double(value) / 1_048_576
        if mb < 1 { return "<1 MB" }
        if mb < 1024 { return "\(Int(mb.rounded())) MB" }
        return String(format: "%.1f GB", mb / 1024)
    }

    /// Replaces the home folder with `~`.
    public static func path(_ path: String, home: String) -> String {
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }

    /// The command line, shortened: the executable's file name, then the arguments.
    public static func command(_ process: ProcessFacts?, home: String) -> String? {
        guard let process, !process.arguments.isEmpty else { return nil }
        var parts = process.arguments
        if let first = parts.first, first.hasPrefix("/") {
            parts[0] = String(first.split(separator: "/").last ?? Substring(first))
        }
        return parts.map { self.path($0, home: home) }.joined(separator: " ")
    }

    public static func scope(_ scope: Scope) -> String {
        switch scope {
        case .loopback: "this Mac only"
        case .interface: "one network"
        case .all: "every network"
        }
    }
}
