import Foundation

/// Parsing `netstat -anv -p tcp`. macOS prints the owning process and pid of every socket there,
/// including sockets of processes this user may not inspect through libproc.
public enum Netstat {
    static let line = try! NSRegularExpression(
        pattern: #"^(tcp4|tcp6|tcp46)\s+\d+\s+\d+\s+(\S+)\s+\S+\s+LISTEN\s+\d+\s+\d+\s+\d+\s+\d+\s+(.+?):(\d+)\s+[0-9a-fA-F]{5}\s"#
    )

    public static func parse(_ output: String) -> [RawSocket] {
        var sockets: [RawSocket] = []
        for raw in output.split(separator: "\n") {
            let text = String(raw)
            let range = NSRange(text.startIndex..., in: text)
            guard let match = line.firstMatch(in: text, range: range), match.numberOfRanges == 5,
                  let proto = Range(match.range(at: 1), in: text),
                  let local = Range(match.range(at: 2), in: text),
                  let name = Range(match.range(at: 3), in: text),
                  let pid = Range(match.range(at: 4), in: text),
                  let pidValue = Int32(text[pid]),
                  let endpoint = splitLocal(String(text[local]), proto: String(text[proto]))
            else { continue }
            sockets.append(RawSocket(
                pid: pidValue, port: endpoint.port, address: endpoint.address,
                processName: text[name].trimmingCharacters(in: .whitespaces)
            ))
        }
        return sockets
    }

    /// `127.0.0.1.8080` -> (127.0.0.1, 8080); `*.5000` -> (0.0.0.0 or ::, 5000); `::1.3000` -> (::1, 3000).
    static func splitLocal(_ local: String, proto: String) -> (address: String, port: UInt16)? {
        guard let dot = local.lastIndex(of: "."), let port = UInt16(local[local.index(after: dot)...]) else { return nil }
        var address = String(local[..<dot])
        if address == "*" { address = proto == "tcp4" ? "0.0.0.0" : "::" }
        return (address, port)
    }
}
