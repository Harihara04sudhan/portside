import Foundation

/// Turning raw sockets and process facts into listeners.
public enum Assemble {
    /// Groups sockets by process and port, then classifies each group.
    /// - Parameters:
    ///   - processes: facts by pid, for every pid that could be read.
    ///   - project: the project for a working directory, or nil.
    public static func listeners(
        sockets: [RawSocket],
        processes: [Int32: ProcessFacts],
        project: (String) -> Project? = { _ in nil }
    ) -> [Listener] {
        struct Key: Hashable { let pid: Int32; let port: UInt16 }
        var groups: [Key: (addresses: Set<String>, name: String?)] = [:]
        for socket in sockets {
            let key = Key(pid: socket.pid, port: socket.port)
            var group = groups[key] ?? ([], nil)
            group.addresses.insert(socket.address)
            group.name = group.name ?? socket.processName
            groups[key] = group
        }

        var out: [Listener] = []
        for (key, group) in groups {
            let addresses = group.addresses.sorted { Address.sortKey($0) < Address.sortKey($1) }
            let facts = processes[key.pid] ?? group.name.map { ProcessFacts(pid: key.pid, name: $0) }
            let found = facts?.workingDirectory.flatMap(project)
            out.append(make(pid: key.pid, port: key.port, addresses: addresses, process: facts, project: found))
        }
        return sorted(out)
    }

    /// Builds one listener. Public so the app and tests can make listeners from plain values.
    public static func make(
        pid: Int32,
        port: UInt16,
        addresses: [String],
        process: ProcessFacts?,
        project: Project? = nil
    ) -> Listener {
        let scope = Address.widest(addresses)
        let verdict = classify(process)
        var listener = Listener(
            pid: pid, port: port, addresses: addresses, scope: scope, process: process,
            kind: verdict.kind, label: verdict.label,
            project: verdict.kind == .devServer || verdict.kind == .service ? project : nil,
            risk: .none, riskReason: "", fix: verdict.fix
        )
        if scope.isExposed {
            listener.risk = verdict.risk
            listener.riskReason = verdict.why
        } else if verdict.kind == .system {
            listener.fix = nil
        }
        if scope == .interface {
            listener.riskReason = listener.riskReason.replacingOccurrences(of: "this network", with: "the network on \(addresses.first { Address.scope(of: $0) == .interface } ?? "that interface")")
        }
        return listener
    }

    struct Verdict {
        var kind: Kind
        var label: String
        var risk: Risk
        var why: String
        var fix: String?
    }

    static func classify(_ process: ProcessFacts?) -> Verdict {
        guard let process else {
            return Verdict(kind: .system, label: "Unknown process", risk: .notice,
                           why: "A process this user may not inspect accepts connections from this network.", fix: nil)
        }
        let name = process.name
        let path = process.executablePath

        if let apple = Catalog.apple[name], path == nil || Catalog.isSystemPath(path) {
            return Verdict(kind: .system, label: apple.label, risk: .notice,
                           why: "A macOS service accepts connections from this network.", fix: apple.note)
        }
        if let framework = Catalog.framework(for: process.arguments.isEmpty ? [name] : process.arguments) {
            return Verdict(kind: .devServer, label: framework.label, risk: framework.risk, why: framework.why, fix: framework.fix)
        }
        if let service = Catalog.service(named: name) {
            return Verdict(kind: .service, label: service.label, risk: service.risk, why: service.why, fix: service.fix)
        }
        if let app = Catalog.appName(for: path) {
            if ["Docker", "OrbStack"].contains(app) {
                return Verdict(kind: .app, label: "\(app) container", risk: .warning,
                               why: "\(app) publishes container ports on every interface unless told otherwise.",
                               fix: "Publish with `-p 127.0.0.1:HOST:CONTAINER`, or write `127.0.0.1:HOST:CONTAINER` under `ports` in compose.")
            }
            if let service = Catalog.service(named: app) {
                return Verdict(kind: .service, label: service.label, risk: service.risk, why: service.why, fix: service.fix)
            }
            return Verdict(kind: .app, label: app, risk: .notice,
                           why: "This app accepts connections from this network.", fix: nil)
        }
        let lower = name.lowercased()
        if Catalog.runtimes.contains(lower) || lower.hasPrefix("python") || lower.hasPrefix("ruby") {
            return Verdict(kind: .devServer, label: name, risk: .warning,
                           why: "Anyone on this network can connect to it.",
                           fix: "Bind it to `127.0.0.1` instead of `0.0.0.0` or `::`.")
        }
        if Catalog.isSystemPath(path) {
            return Verdict(kind: .system, label: name, risk: .notice,
                           why: "A macOS process accepts connections from this network.", fix: nil)
        }
        // A binary built inside the folder it runs from: `go run`, `cargo run`, `swift run`, ./server.
        if let directory = process.workingDirectory, directory != "/", let path, isBuiltInProject(path: path, directory: directory) {
            return Verdict(kind: .devServer, label: name, risk: .warning,
                           why: "Anyone on this network can connect to it.",
                           fix: "Bind it to `127.0.0.1` instead of `0.0.0.0` or `::`.")
        }
        return Verdict(kind: .service, label: name, risk: .notice,
                       why: "It accepts connections from this network.", fix: nil)
    }

    static func isBuiltInProject(path: String, directory: String) -> Bool {
        if path.hasPrefix(directory + "/") { return true }
        // `go run` builds into a temporary folder.
        if path.contains("/go-build") { return true }
        return ["/target/debug/", "/target/release/", "/.build/debug/", "/.build/release/"].contains { path.contains($0) }
    }

    /// Riskiest first, then dev servers before services, apps and macOS, then by port.
    public static func sorted(_ listeners: [Listener]) -> [Listener] {
        listeners.sorted {
            if $0.risk != $1.risk { return $0.risk > $1.risk }
            if $0.kind != $1.kind { return $0.kind < $1.kind }
            if $0.port != $1.port { return $0.port < $1.port }
            return $0.pid < $1.pid
        }
    }
}
