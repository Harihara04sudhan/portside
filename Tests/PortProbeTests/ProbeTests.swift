import Darwin
import Foundation
import Testing
import PortCore
@testable import PortProbe

/// Opens a real listening socket on loopback, so the probe has something of ours to find.
/// Loopback only: binding every interface could raise the macOS firewall prompt.
final class LoopbackServer {
    let fd: Int32
    let port: UInt16

    init?(ipv6: Bool = false) {
        let family = ipv6 ? AF_INET6 : AF_INET
        let fd = socket(family, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var bound: Int32
        if ipv6 {
            var address = sockaddr_in6()
            address.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            address.sin6_family = sa_family_t(AF_INET6)
            address.sin6_addr = in6addr_loopback
            bound = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in6>.size)) }
            }
        } else {
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            bound = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
            }
        }
        guard bound == 0, listen(fd, 4) == 0 else { close(fd); return nil }

        var storage = sockaddr_storage()
        var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
        _ = withUnsafeMutablePointer(to: &storage) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        let port: UInt16 = withUnsafePointer(to: &storage) { pointer in
            ipv6
                ? pointer.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { UInt16(bigEndian: $0.pointee.sin6_port) }
                : pointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt16(bigEndian: $0.pointee.sin_port) }
        }
        self.fd = fd
        self.port = port
    }

    deinit { close(fd) }
}

@Suite(.serialized) struct ProbeAgainstThisProcess {
    @Test func findsOurIPv4Listener() throws {
        let server = try #require(LoopbackServer())
        let listeners = Probe.listeners(Probe.Options(useNetstat: false))
        let mine = try #require(listeners.first { $0.pid == getpid() && $0.port == server.port })
        #expect(mine.addresses == ["127.0.0.1"])
        #expect(mine.scope == .loopback)
        #expect(mine.risk == .none)
        #expect(mine.process?.startMicros != nil)
        #expect(mine.process?.executablePath != nil)
        #expect(mine.process?.arguments.isEmpty == false)
        #expect(mine.process?.workingDirectory != nil)
    }

    @Test func findsOurIPv6Listener() throws {
        let server = try #require(LoopbackServer(ipv6: true))
        let mine = try #require(Probe.listeners(Probe.Options(useNetstat: false)).first { $0.pid == getpid() && $0.port == server.port })
        #expect(mine.addresses == ["::1"])
        #expect(mine.scope == .loopback)
    }

    @Test func netstatAndLibprocDoNotDoubleCount() throws {
        let server = try #require(LoopbackServer())
        let mine = Probe.listeners().filter { $0.pid == getpid() && $0.port == server.port }
        #expect(mine.count == 1)
        #expect(mine.first?.addresses == ["127.0.0.1"])
    }

    @Test func closedSocketsDisappear() throws {
        var server = LoopbackServer()
        let port = try #require(server?.port)
        server = nil
        #expect(!Probe.listeners(Probe.Options(useNetstat: false)).contains { $0.pid == getpid() && $0.port == port })
    }
}

@Suite struct Stopping {
    @Test func refusesWhenThePidWasReused() throws {
        let listener = Assemble.make(
            pid: getpid(), port: 1, addresses: ["127.0.0.1"],
            process: ProcessFacts(pid: getpid(), name: "test", startMicros: 42)
        )
        #expect(Probe.stop(listener) == .replaced)
        #expect(!Probe.isRunning(listener))
    }

    @Test func stopsAChildProcess() throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["30"]
        try child.run()
        defer { if child.isRunning { child.terminate() } }

        let start = try #require(Kernel.startMicros(of: child.processIdentifier))
        let listener = Assemble.make(
            pid: child.processIdentifier, port: 1, addresses: ["127.0.0.1"],
            process: ProcessFacts(pid: child.processIdentifier, name: "sleep", startMicros: start)
        )
        #expect(Probe.isRunning(listener))
        #expect(Probe.stop(listener) == .signalled)
        child.waitUntilExit()
        #expect(child.terminationReason == .uncaughtSignal)
        #expect(Probe.stop(listener) == .gone)
    }

    @Test func refusesLaunchd() {
        let listener = Assemble.make(pid: 1, port: 1, addresses: ["127.0.0.1"], process: nil)
        #expect(Probe.stop(listener) == .notPermitted)
    }
}

@Suite struct Machine {
    @Test func kernelReadsArguments() {
        let arguments = Kernel.arguments(of: getpid())
        #expect(!arguments.isEmpty)
        #expect(Kernel.arguments(of: 999_999) == [])
    }

    @Test func lanAddressesAreIPv4AndNotLoopback() {
        for entry in Network.lanAddresses() {
            #expect(!entry.address.hasPrefix("127."))
            #expect(entry.address.split(separator: ".").count == 4)
        }
    }
}
