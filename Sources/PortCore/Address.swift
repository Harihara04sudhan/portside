/// Reading local addresses.
public enum Address {
    /// How far a socket bound to `address` reaches.
    public static func scope(of address: String) -> Scope {
        let a = address.lowercased()
        if a == "0.0.0.0" || a == "::" || a == "*" || a == "::ffff:0.0.0.0" { return .all }
        if isLoopback(a) { return .loopback }
        return .interface
    }

    public static func isLoopback(_ address: String) -> Bool {
        var a = address.lowercased()
        if let zone = a.firstIndex(of: "%") { a = String(a[..<zone]) }
        if a == "::1" || a == "localhost" { return true }
        if a.hasPrefix("::ffff:") { a = String(a.dropFirst(7)) }
        return a.hasPrefix("127.")
    }

    /// The widest scope among several addresses: one wildcard bind exposes the port.
    public static func widest(_ addresses: [String]) -> Scope {
        addresses.map(scope(of:)).max() ?? .loopback
    }

    /// Sort key that puts wildcard binds first, then interfaces, then loopback, IPv4 before IPv6.
    static func sortKey(_ address: String) -> (Int, Int, String) {
        (-scope(of: address).order, address.contains(":") ? 1 : 0, address)
    }
}
