import Foundation

/// One listening TCP socket, as the kernel reports it.
public struct RawSocket: Hashable, Sendable, Codable {
    public var pid: Int32
    public var port: UInt16
    /// The local address in text form: `127.0.0.1`, `::1`, `0.0.0.0`, `::`, or an interface address.
    public var address: String
    /// The process name, when the source knows it but the process itself could not be read.
    public var processName: String?

    public init(pid: Int32, port: UInt16, address: String, processName: String? = nil) {
        self.pid = pid
        self.port = port
        self.address = address
        self.processName = processName
    }
}

/// What is known about the process behind a socket. Fields stay nil when macOS does not let
/// an unprivileged user read them (processes of other users, mostly).
public struct ProcessFacts: Hashable, Sendable, Codable {
    public var pid: Int32
    public var parentPid: Int32?
    public var uid: UInt32?
    public var name: String
    public var executablePath: String?
    public var arguments: [String]
    public var workingDirectory: String?
    /// Microseconds since 1970. With the pid, this identifies one process for its whole life.
    public var startMicros: UInt64?
    public var residentBytes: UInt64?

    public init(
        pid: Int32,
        parentPid: Int32? = nil,
        uid: UInt32? = nil,
        name: String,
        executablePath: String? = nil,
        arguments: [String] = [],
        workingDirectory: String? = nil,
        startMicros: UInt64? = nil,
        residentBytes: UInt64? = nil
    ) {
        self.pid = pid
        self.parentPid = parentPid
        self.uid = uid
        self.name = name
        self.executablePath = executablePath
        self.arguments = arguments
        self.workingDirectory = workingDirectory
        self.startMicros = startMicros
        self.residentBytes = residentBytes
    }

    public var startDate: Date? {
        startMicros.map { Date(timeIntervalSince1970: Double($0) / 1_000_000) }
    }
}

/// How far a listener reaches.
public enum Scope: String, Comparable, Sendable, Codable {
    /// Only this Mac can connect.
    case loopback
    /// Bound to one interface address, so reachable from that network.
    case interface
    /// Bound to every interface, so reachable from every network this Mac is on.
    case all

    var order: Int {
        switch self {
        case .loopback: 0
        case .interface: 1
        case .all: 2
        }
    }

    public static func < (a: Scope, b: Scope) -> Bool { a.order < b.order }

    public var isExposed: Bool { self != .loopback }
}

public enum Kind: String, Comparable, Sendable, Codable, CaseIterable {
    /// Something you started from a project: Vite, Next.js, Flask, Rails, a Go binary.
    case devServer
    /// A database, model server, proxy or command line tool, usually started by Homebrew or by hand.
    case service
    /// A process inside an application bundle.
    case app
    /// Part of macOS, or a process this user may not inspect.
    case system

    public static func < (a: Kind, b: Kind) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }

    public var title: String {
        switch self {
        case .devServer: "Dev servers"
        case .service: "Services and tools"
        case .app: "Apps"
        case .system: "macOS and other users"
        }
    }
}

public enum Risk: String, Comparable, Sendable, Codable, CaseIterable {
    case none
    case notice
    case warning
    case high

    public static func < (a: Risk, b: Risk) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }
}

public struct Project: Hashable, Sendable, Codable {
    public var name: String
    public var path: String

    public init(name: String, path: String) {
        self.name = name
        self.path = path
    }
}

/// One process listening on one port, with everything Portside says about it.
public struct Listener: Hashable, Sendable, Codable, Identifiable {
    public var id: String { "\(pid):\(port)" }
    public var pid: Int32
    public var port: UInt16
    /// Every local address the process listens on for this port, sorted.
    public var addresses: [String]
    public var scope: Scope
    public var process: ProcessFacts?
    public var kind: Kind
    /// A human name for what is running: "Vite", "PostgreSQL", "AirPlay Receiver".
    public var label: String
    public var project: Project?
    public var risk: Risk
    /// Why the risk is what it is, in one sentence. Empty when there is no risk.
    public var riskReason: String
    /// How to make it listen on this Mac only, when Portside knows.
    public var fix: String?

    public init(
        pid: Int32,
        port: UInt16,
        addresses: [String],
        scope: Scope,
        process: ProcessFacts?,
        kind: Kind,
        label: String,
        project: Project?,
        risk: Risk,
        riskReason: String,
        fix: String?
    ) {
        self.pid = pid
        self.port = port
        self.addresses = addresses
        self.scope = scope
        self.process = process
        self.kind = kind
        self.label = label
        self.project = project
        self.risk = risk
        self.riskReason = riskReason
        self.fix = fix
    }

    public var processName: String { process?.name ?? "unknown" }

    /// Plain HTTP is a guess, but the right one for nearly every dev server.
    public var localURL: URL? { URL(string: "http://localhost:\(port)") }

    public var looksLikeHTTP: Bool {
        kind == .devServer || Catalog.httpLabels.contains(label)
    }
}
