import Foundation

/// Classifies a server host as local (same machine or private network) or not, so the UI can
/// warn when credentials would cross the internet over plain HTTP.
public enum HostLocality {
    /// True for localhost, `.local` mDNS names, single-label names, and loopback, private
    /// (RFC 1918, CGNAT/Tailscale 100.64/10, IPv6 ULA) and link-local IP addresses.
    public static func isLocal(_ host: String) -> Bool {
        var h = host.trimmingCharacters(in: .whitespaces).lowercased()
        if h.hasPrefix("["), h.hasSuffix("]") { h = String(h.dropFirst().dropLast()) }
        if let zone = h.firstIndex(of: "%") { h = String(h[..<zone]) }
        while h.hasSuffix(".") { h.removeLast() }
        guard !h.isEmpty else { return false }

        if let v4 = ipv4Octets(h) { return isLocalIPv4(v4) }
        if h.contains(":") {
            guard let v6 = ipv6Bytes(h) else { return false }
            return isLocalIPv6(v6)
        }
        if h == "localhost" || h.hasSuffix(".localhost") || h.hasSuffix(".local") { return true }
        return !h.contains(".")
    }

    private static func ipv4Octets(_ s: String) -> [UInt8]? {
        var addr = in_addr()
        guard inet_pton(AF_INET, s, &addr) == 1 else { return nil }
        return withUnsafeBytes(of: addr) { Array($0) }
    }

    private static func ipv6Bytes(_ s: String) -> [UInt8]? {
        var addr = in6_addr()
        guard inet_pton(AF_INET6, s, &addr) == 1 else { return nil }
        return withUnsafeBytes(of: addr) { Array($0) }
    }

    private static func isLocalIPv4(_ o: [UInt8]) -> Bool {
        switch (o[0], o[1]) {
        case (127, _), (10, _), (192, 168), (169, 254): return true
        case (172, 16...31), (100, 64...127): return true
        default: return false
        }
    }

    private static func isLocalIPv6(_ b: [UInt8]) -> Bool {
        if b[0..<15].allSatisfy({ $0 == 0 }) && b[15] == 1 { return true }
        if b[0..<10].allSatisfy({ $0 == 0 }) && b[10] == 0xff && b[11] == 0xff {
            return isLocalIPv4(Array(b[12..<16]))
        }
        if b[0] & 0xfe == 0xfc { return true }
        if b[0] == 0xfe && b[1] & 0xc0 == 0x80 { return true }
        return false
    }
}

extension ServerConfig {
    /// True when the connection is plain HTTP to a non-local host and a username or password
    /// is set: Basic auth would then travel readable across the network.
    public var sendsCredentialsInCleartext: Bool {
        guard !username.isEmpty || !password.isEmpty,
              let url, url.scheme == "http", let host = url.host else { return false }
        return !HostLocality.isLocal(host)
    }
}
