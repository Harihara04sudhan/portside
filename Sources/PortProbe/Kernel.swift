import Darwin
import Foundation
import PortCore

/// Thin wrappers over libproc and sysctl. Everything here works without admin rights for
/// this user's own processes; for other users' processes most calls fail and return nil.
enum Kernel {
    static func allPids() -> [pid_t] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 128)
        let count = pids.withUnsafeMutableBytes { buffer in
            proc_listallpids(buffer.baseAddress, Int32(buffer.count))
        }
        guard count > 0 else { return [] }
        return pids.prefix(Int(count)).filter { $0 > 0 }
    }

    /// Listening TCP sockets of one process, or nil when its descriptors may not be read.
    static func listeningSockets(of pid: pid_t) -> [RawSocket]? {
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return nil }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / stride + 16)
        let used = fds.withUnsafeMutableBytes { buffer in
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, buffer.baseAddress, Int32(buffer.count))
        }
        guard used > 0 else { return nil }

        var out: [RawSocket] = []
        for fd in fds.prefix(Int(used) / stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let wanted = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, wanted) == wanted,
                  info.psi.soi_kind == Int32(SOCKINFO_TCP)
            else { continue }
            let tcp = info.psi.soi_proto.pri_tcp
            guard tcp.tcpsi_state == TSI_S_LISTEN else { continue }
            let ini = tcp.tcpsi_ini
            let port = UInt16(bigEndian: UInt16(truncatingIfNeeded: ini.insi_lport))
            for address in addresses(of: ini) {
                out.append(RawSocket(pid: pid, port: port, address: address))
            }
        }
        return out
    }

    /// An IPv6 socket that also accepts IPv4 (`vflag` has both bits) and is bound to `::`
    /// reports as `::`, which already means every interface on both families.
    static func addresses(of ini: in_sockinfo) -> [String] {
        let v4 = ini.insi_vflag & UInt8(INI_IPV4) != 0
        let v6 = ini.insi_vflag & UInt8(INI_IPV6) != 0
        var laddr = ini.insi_laddr
        if v6 {
            let text = withUnsafePointer(to: &laddr.ina_6) { ntop(AF_INET6, UnsafeRawPointer($0)) }
            return [text]
        }
        if v4 {
            let text = withUnsafePointer(to: &laddr.ina_46.i46a_addr4) { ntop(AF_INET, UnsafeRawPointer($0)) }
            return [text]
        }
        return []
    }

    static func ntop(_ family: Int32, _ pointer: UnsafeRawPointer) -> String {
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN) + 1)
        let ok = buffer.withUnsafeMutableBufferPointer { out in
            inet_ntop(family, pointer, out.baseAddress, socklen_t(out.count)) != nil
        }
        guard ok else { return family == AF_INET6 ? "::" : "0.0.0.0" }
        return buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }

    static func facts(of pid: pid_t) -> ProcessFacts? {
        var bsd = proc_bsdinfo()
        let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.size)
        let haveBSD = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, bsdSize) == bsdSize

        let path = executablePath(of: pid)
        var name = haveBSD ? string(fromTuple: bsd.pbi_name) : ""
        if name.isEmpty, haveBSD { name = string(fromTuple: bsd.pbi_comm) }
        if name.isEmpty, let path { name = String(path.split(separator: "/").last ?? "") }
        if name.isEmpty {
            var buffer = [CChar](repeating: 0, count: 256)
            proc_name(pid, &buffer, 256)
            name = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        }
        guard !name.isEmpty || haveBSD || path != nil else { return nil }

        var task = proc_taskinfo()
        let taskSize = Int32(MemoryLayout<proc_taskinfo>.size)
        let resident: UInt64? = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, taskSize) == taskSize ? task.pti_resident_size : nil

        return ProcessFacts(
            pid: pid,
            parentPid: haveBSD ? Int32(bsd.pbi_ppid) : nil,
            uid: haveBSD ? bsd.pbi_uid : nil,
            name: name,
            executablePath: path,
            arguments: arguments(of: pid),
            workingDirectory: workingDirectory(of: pid),
            startMicros: haveBSD ? bsd.pbi_start_tvsec * 1_000_000 + bsd.pbi_start_tvusec : nil,
            residentBytes: resident
        )
    }

    /// Microseconds since 1970 at which the process started, used to tell a process from a
    /// later one that reuses its pid.
    static func startMicros(of pid: pid_t) -> UInt64? {
        var bsd = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, size) == size else { return nil }
        return bsd.pbi_start_tvsec * 1_000_000 + bsd.pbi_start_tvusec
    }

    static func executablePath(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }

    static func workingDirectory(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = string(fromTuple: info.pvi_cdir.vip_path)
        return path.isEmpty ? nil : path
    }

    /// argv from `KERN_PROCARGS2`: an argc, the executable path, padding, then argc strings.
    static func arguments(of pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return [] }
        let argc = buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        guard argc > 0 else { return [] }

        var index = MemoryLayout<Int32>.size
        while index < size && buffer[index] != 0 { index += 1 }
        while index < size && buffer[index] == 0 { index += 1 }

        var out: [String] = []
        while out.count < Int(argc) && index < size {
            let start = index
            while index < size && buffer[index] != 0 { index += 1 }
            out.append(String(decoding: buffer[start..<index], as: UTF8.self))
            index += 1
        }
        return out
    }

    static func string<T>(fromTuple tuple: T) -> String {
        withUnsafeBytes(of: tuple) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
