import Foundation
import TransmissionKit

func testHostLocality(_ t: TestHarness) async {
    print("\nHost locality (cleartext credential warning)")

    let rfc1918 = [[10, 0, 0, 5], [10, 255, 255, 254], [192, 168, 0, 1], [192, 168, 255, 254]]
        .map { $0.map(String.init).joined(separator: ".") }
    let local = rfc1918 + rfc1918.map { "::ffff:\($0)" } + [
        "localhost", "LOCALHOST", "nas.localhost", "nas.local", "NAS.local.", "nas",
        "127.0.0.1", "127.8.9.10", "172.16.0.1", "100.64.0.1", "100.101.102.103", "172.31.255.254",
        "169.254.3.4", "::1", "[::1]", "fe80::1", "fe80::1%en0", "fd12:3456::1", "fc00::1",
    ]
    for host in local {
        await t.test("\(host) is local") {
            try t.expect(HostLocality.isLocal(host), "\(host) should be local")
        }
    }

    let remote = [
        "seedbox.example.com", "example.org", "8.8.8.8", "172.32.0.1", "100.63.255.255", "100.128.0.1", "172.15.0.1",
        "192.169.1.1", "2001:db8::1", "::ffff:8.8.8.8", "fe00::1", "",
    ]
    for host in remote {
        await t.test("\(host.isEmpty ? "<empty>" : host) is not local") {
            try t.expect(!HostLocality.isLocal(host), "\(host) should not be local")
        }
    }

    await t.test("Cleartext warning: HTTP + remote host + credentials") {
        let c = ServerConfig(host: "seedbox.example.com", useHTTPS: false, username: "u", password: "p")
        try t.expect(c.sendsCredentialsInCleartext, "should warn")
    }
    await t.test("No cleartext warning with HTTPS") {
        let c = ServerConfig(host: "seedbox.example.com", useHTTPS: true, username: "u", password: "p")
        try t.expect(!c.sendsCredentialsInCleartext, "should not warn")
    }
    await t.test("No cleartext warning without credentials") {
        let c = ServerConfig(host: "seedbox.example.com", useHTTPS: false)
        try t.expect(!c.sendsCredentialsInCleartext, "should not warn")
    }
    await t.test("No cleartext warning for a LAN host") {
        let c = ServerConfig(host: "172.16.0.10", useHTTPS: false, username: "u", password: "p")
        try t.expect(!c.sendsCredentialsInCleartext, "should not warn")
    }
    await t.test("Scheme typed into the host field wins over the toggle") {
        let https = ServerConfig(host: "https://seedbox.example.com:9091", useHTTPS: false, username: "u")
        try t.expect(!https.sendsCredentialsInCleartext, "explicit https should not warn")
        let http = ServerConfig(host: "http://seedbox.example.com", useHTTPS: true, username: "u")
        try t.expect(http.sendsCredentialsInCleartext, "explicit http should warn")
    }
    await t.test("Bracketed IPv6 host with port") {
        let c = ServerConfig(host: "[fd00::5]:9091", useHTTPS: false, username: "u")
        try t.expect(!c.sendsCredentialsInCleartext, "ULA should not warn")
    }
}
