import Darwin
import Foundation
import PortCore

/// Reads every listening TCP port on this Mac.
public enum Probe {
    public struct Options: Sendable {
        /// Also ask netstat, which sees sockets of processes libproc may not read.
        public var useNetstat: Bool
        public init(useNetstat: Bool = true) { self.useNetstat = useNetstat }
    }

    public static func listeners(_ options: Options = Options()) -> [Listener] {
        var sockets: [RawSocket] = []
        var processes: [Int32: ProcessFacts] = [:]
        var readable: Set<Int32> = []

        for pid in Kernel.allPids() {
            guard let found = Kernel.listeningSockets(of: pid) else { continue }
            readable.insert(pid)
            guard !found.isEmpty else { continue }
            sockets.append(contentsOf: found)
        }

        if options.useNetstat, let output = run("/usr/sbin/netstat", ["-anv", "-p", "tcp"]) {
            // Only what libproc could not read, so the two sources never double count.
            sockets.append(contentsOf: Netstat.parse(output).filter { !readable.contains($0.pid) })
        }

        for pid in Set(sockets.map(\.pid)) {
            if let facts = Kernel.facts(of: pid) { processes[pid] = facts }
        }

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var projects: [String: Project?] = [:]
        let find: (String) -> Project? = { directory in
            if let cached = projects[directory] { return cached }
            let found = ProjectFinder.find(
                from: directory, home: home,
                exists: { FileManager.default.fileExists(atPath: $0) },
                read: { try? String(contentsOfFile: $0, encoding: .utf8) }
            )
            projects[directory] = found
            return found
        }
        return Assemble.listeners(sockets: sockets, processes: processes, project: find)
    }

    public enum StopResult: Equatable, Sendable {
        case signalled
        /// The process has already exited.
        case gone
        /// The pid now belongs to a different process, so nothing was sent.
        case replaced
        case notPermitted
        case failed(Int32)
    }

    /// Sends SIGTERM (or SIGKILL when `force`) to a listener's process, but only if the pid
    /// still belongs to the same process that was listed: a pid can be reused within seconds.
    public static func stop(_ listener: Listener, force: Bool = false) -> StopResult {
        let pid = listener.pid
        guard pid > 1 else { return .notPermitted }
        guard let now = Kernel.startMicros(of: pid) else { return .gone }
        if let then = listener.process?.startMicros, then != now { return .replaced }
        if kill(pid, force ? SIGKILL : SIGTERM) == 0 { return .signalled }
        switch errno {
        case ESRCH: return .gone
        case EPERM: return .notPermitted
        default: return .failed(errno)
        }
    }

    public static func isRunning(_ listener: Listener) -> Bool {
        guard let now = Kernel.startMicros(of: listener.pid) else { return false }
        return listener.process?.startMicros.map { $0 == now } ?? true
    }

    static func run(_ executable: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}

/// This Mac's network addresses, for links a phone on the same Wi-Fi can open.
public enum Network {
    /// IPv4 addresses of interfaces that are up, skipping loopback, link-local and tunnels.
    public static func lanAddresses() -> [(interface: String, address: String)] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }
        var out: [(String, String)] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }
            let flags = Int32(entry.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0,
                  let addr = entry.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET)
            else { continue }
            let name = String(cString: entry.pointee.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("bridge") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0
            else { continue }
            let address = host.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
            if address.hasPrefix("169.254.") { continue }
            out.append((name, address))
        }
        return out.sorted { $0.0 < $1.0 }
    }

    /// Whether the macOS application firewall is on, or nil when it cannot be told.
    public static func firewallEnabled() -> Bool? {
        guard let output = Probe.run("/usr/libexec/ApplicationFirewall/socketfilterfw", ["--getglobalstate"]) else { return nil }
        if output.localizedCaseInsensitiveContains("enabled") { return true }
        if output.localizedCaseInsensitiveContains("disabled") { return false }
        return nil
    }
}
