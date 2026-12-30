import Foundation
import TransmissionKit

let t = TestHarness()

func makeClient() -> RPCClient {
    let config = ServerConfig(host: "127.0.0.1", port: 9091)
    return RPCClient(config: config, session: MockURLProtocol.makeSession())
}

print("RPCClient")

await t.test("port-test sends the method and reads port-is-open") {
    MockURLProtocol.reset()
    MockURLProtocol.handler = { _, _ in
        (200, [:], #"{"result":"success","arguments":{"port-is-open":true},"tag":0}"#.data(using: .utf8)!)
    }
    try t.expectEqual(try await makeClient().portTest(), true)
    let sent = MockURLProtocol.lastBodies.last.map { String(decoding: $0, as: UTF8.self) } ?? ""
    try t.expect(sent.contains("\"port-test\""), "the method is port-test")
}

await t.test("Resends the request with the session id after the 409 handshake") {
    MockURLProtocol.reset()
    let successBody = #"{"result":"success","arguments":{"torrents":[{"id":1,"name":"A"}]},"tag":0}"#.data(using: .utf8)!
    MockURLProtocol.handler = { request, count in
        if count == 1 {
            try? t.expect(request.value(forHTTPHeaderField: "X-Transmission-Session-Id") == nil, "no session id on the first call")
            return (409, ["X-Transmission-Session-Id": "TOKEN-123"], Data())
        } else {
            try? t.expect(request.value(forHTTPHeaderField: "X-Transmission-Session-Id") == "TOKEN-123", "the session id must be sent back")
            return (200, [:], successBody)
        }
    }
    let torrents = try await makeClient().torrentGet()
    try t.expectEqual(MockURLProtocol.requestCount, 2)
    try t.expectEqual(torrents.count, 1)
    try t.expectEqual(torrents.first?.name, "A")
}

await t.test("The request envelope has method/arguments/tag format") {
    MockURLProtocol.reset()
    let successBody = #"{"result":"success","arguments":{"torrents":[]},"tag":0}"#.data(using: .utf8)!
    MockURLProtocol.handler = { _, _ in (200, [:], successBody) }
    _ = try await makeClient().torrentGet(fields: ["id", "name"], ids: .ids([.id(7)]))
    let body = try t.unwrap(MockURLProtocol.lastBodies.last)
    let json = try t.unwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    try t.expectEqual(json["method"] as? String, "torrent-get")
    let args = try t.unwrap(json["arguments"] as? [String: Any])
    try t.expectEqual(args["fields"] as? [String], ["id", "name"])
    try t.expectEqual(args["format"] as? String, "objects")
    try t.expectEqual(args["ids"] as? [Int], [7])
}

await t.test("No ids key is sent for .all") {
    MockURLProtocol.reset()
    let successBody = #"{"result":"success","arguments":{"torrents":[]},"tag":0}"#.data(using: .utf8)!
    MockURLProtocol.handler = { _, _ in (200, [:], successBody) }
    _ = try await makeClient().torrentGet(ids: .all)
    let body = try t.unwrap(MockURLProtocol.lastBodies.last)
    let json = try t.unwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    let args = try t.unwrap(json["arguments"] as? [String: Any])
    try t.expect(args["ids"] == nil, "the ids key must not be present")
}

await t.test("A non-success result throws an error") {
    MockURLProtocol.reset()
    let body = #"{"result":"invalid argument","arguments":{},"tag":0}"#.data(using: .utf8)!
    MockURLProtocol.handler = { _, _ in (200, [:], body) }
    var threw = false
    do { _ = try await makeClient().torrentGet() } catch is RPCError { threw = true }
    try t.expect(threw, "it should have thrown an RPCError")
}

await t.test("A 401 results in an unauthorized error") {
    MockURLProtocol.reset()
    MockURLProtocol.handler = { _, _ in (401, [:], Data()) }
    var threw = false
    do { _ = try await makeClient().torrentGet() } catch is RPCError { threw = true }
    try t.expect(threw, "it should have thrown an RPCError")
}

print("\nModel decoding")

await t.test("Torrent decoding from camelCase fields") {
    let json = #"{"id":42,"name":"Ubuntu ISO","status":4,"percentDone":0.5,"rateDownload":1024,"uploadRatio":1.25,"peersConnected":3,"addedDate":1700000000,"error":0}"#.data(using: .utf8)!
    let torrent = try JSONDecoder().decode(Torrent.self, from: json)
    try t.expectEqual(torrent.id, 42)
    try t.expectEqual(torrent.displayName, "Ubuntu ISO")
    try t.expect(torrent.statusValue == .downloading, "downloading status")
    try t.expectEqual(torrent.progress, 0.5)
    try t.expectEqual(torrent.downloadRate, 1024)
    try t.expectEqual(torrent.ratio, 1.25)
    try t.expectEqual(torrent.connectedPeers, 3)
    try t.expect(!torrent.hasError, "there should be no error")
    try t.expect(torrent.addedDateValue != nil, "there should be an added date")
}

await t.test("Default values for missing fields") {
    let json = #"{"id":1}"#.data(using: .utf8)!
    let torrent = try JSONDecoder().decode(Torrent.self, from: json)
    try t.expectEqual(torrent.id, 1)
    try t.expectEqual(torrent.displayName, "—")
    try t.expect(torrent.statusValue == .stopped, "stopped by default")
    try t.expectEqual(torrent.progress, 0)
}

await t.test("FileStat priority decoding") {
    let json = #"{"bytesCompleted":100,"wanted":true,"priority":1}"#.data(using: .utf8)!
    let stat = try JSONDecoder().decode(TorrentFileStat.self, from: json)
    try t.expect(stat.wanted, "wanted")
    try t.expect(stat.priorityValue == .high, "high priority")
}

await t.test("SessionInfo kebab-case fields") {
    let json = #"{"version":"4.0.5","rpc-version":17,"download-dir":"/downloads","speed-limit-down":500,"alt-speed-enabled":true}"#.data(using: .utf8)!
    let info = try JSONDecoder().decode(SessionInfo.self, from: json)
    try t.expectEqual(info.version, "4.0.5")
    try t.expectEqual(info.rpcVersion, 17)
    try t.expectEqual(info.downloadDir, "/downloads")
    try t.expectEqual(info.speedLimitDown, 500)
    try t.expectEqual(info.altSpeedEnabled, true)
}

print("\nSort keys")

await t.test("sizeSortKey prefers sizeWhenDone, then falls back to totalSize") {
    var a = Torrent(id: 1); a.sizeWhenDone = 500; a.totalSize = 900
    try t.expectEqual(a.sizeSortKey, 500)
    var b = Torrent(id: 2); b.totalSize = 700
    try t.expectEqual(b.sizeSortKey, 700)
    try t.expectEqual(Torrent(id: 3).sizeSortKey, 0)
}

await t.test("etaSortKey sorts unknown ETA to the end") {
    var known = Torrent(id: 1); known.eta = 120
    try t.expectEqual(known.etaSortKey, 120)
    var unknown = Torrent(id: 2); unknown.eta = -1
    try t.expectEqual(unknown.etaSortKey, Int.max)
    try t.expectEqual(Torrent(id: 3).etaSortKey, Int.max) // missing field
}

await t.test("Sorting by addedDateSortKey puts the newest first (reverse)") {
    var old = Torrent(id: 1); old.addedDate = 1_000
    var new = Torrent(id: 2); new.addedDate = 2_000
    let sorted = [old, new].sorted(using: [KeyPathComparator(\Torrent.addedDateSortKey, order: .reverse)])
    try t.expectEqual(sorted.map(\.id), [2, 1])
}

await t.test("Optional-column sort keys default to 0 / empty for missing fields") {
    let empty = Torrent(id: 1)
    try t.expectEqual(empty.doneDateSortKey, 0)
    try t.expectEqual(empty.remainingSortKey, 0)
    try t.expectEqual(empty.folderText, "")
    try t.expectEqual(empty.labelsText, "")
    var full = Torrent(id: 2); full.labels = ["movies", "hd"]; full.downloadDir = "/data/x"
    try t.expectEqual(full.labelsText, "movies, hd")
    try t.expectEqual(full.folderText, "/data/x")
}

print("\nSidebarGroups (tracker / folder / label filters)")

func mkTracked(_ id: Int, dir: String? = nil, announces: [String] = [], labels: [String]? = nil) -> Torrent {
    var t = Torrent(id: id); t.downloadDir = dir; t.labels = labels
    t.trackers = announces.map { Tracker(announce: $0) }
    return t
}

await t.test("trackerHosts: distinct announce hosts in tracker order, invalid URLs skipped") {
    let t1 = mkTracked(1, announces: ["udp://b.example:80/announce", "http://a.example/announce",
                                      "https://b.example/x", "not a url"])
    try t.expectEqual(t1.trackerHosts, ["b.example", "a.example"])
    try t.expectEqual(t1.trackerText, "b.example, a.example")
    try t.expectEqual(Torrent(id: 2).trackerHosts, [])
}

await t.test("Tracker groups count each torrent once per host, sorted naturally") {
    let groups = SidebarGroups.trackers([
        mkTracked(1, announces: ["http://t10.example/a", "udp://t10.example:1/a"]),
        mkTracked(2, announces: ["http://t9.example/a", "http://t10.example/a"]),
        mkTracked(3),
    ])
    try t.expectEqual(groups, [.init(value: "t9.example", count: 1), .init(value: "t10.example", count: 2)])
}

await t.test("Folder groups merge trailing slashes and skip empty paths") {
    let groups = SidebarGroups.folders([mkTracked(1, dir: "/data/tv/"), mkTracked(2, dir: "/data/tv"),
                                        mkTracked(3, dir: ""), mkTracked(4, dir: "/")])
    try t.expectEqual(groups, [.init(value: "/", count: 1), .init(value: "/data/tv", count: 2)])
    try t.expect(SidebarGroups.matchesFolder(mkTracked(5, dir: "/data/tv/"), "/data/tv"), "trailing slash matches")
    try t.expect(!SidebarGroups.matchesFolder(mkTracked(6, dir: "/data/tv2"), "/data/tv"), "no prefix match")
}

await t.test("Folder titles: last component, full path only where it would be ambiguous") {
    let titles = SidebarGroups.folderTitles(["/a/tv", "/b/tv", "/a/movies", "/"])
    try t.expectEqual(titles["/a/tv"], "/a/tv")
    try t.expectEqual(titles["/b/tv"], "/b/tv")
    try t.expectEqual(titles["/a/movies"], "movies")
    try t.expectEqual(titles["/"], "/")
}

await t.test("Seeds / Leechers: connected peers + the largest tracker-reported swarm count") {
    var t1 = Torrent(id: 1); t1.peersSendingToUs = 3; t1.peersGettingFromUs = 2
    try t.expectEqual(t1.seedsText, "3")            // tracker stats not fetched yet
    try t.expectEqual(t1.seedsSortKey, -1)
    t1.trackerStats = [TrackerStat(seederCount: 120, leecherCount: -1), TrackerStat(seederCount: 80, leecherCount: 40),
                       TrackerStat(seederCount: -1, leecherCount: nil)]
    try t.expectEqual(t1.seedsText, "3 (120)")
    try t.expectEqual(t1.leechersText, "2 (40)")
    try t.expectEqual(t1.seedsSortKey, 120)
    t1.trackerStats = [TrackerStat(seederCount: -1, leecherCount: -1)]   // tracker has not scraped yet
    try t.expectEqual(t1.seedsText, "3")
    let sorted = TorrentSort.apply([t1, { var x = Torrent(id: 2); x.trackerStats = [TrackerStat(seederCount: 5)]; return x }()],
                                   [KeyPathComparator(\Torrent.seedsSortKey, order: .reverse)])
    try t.expectEqual(sorted.map(\.id), [2, 1])
}

await t.test("Label groups count torrents per label") {
    let groups = SidebarGroups.labels([mkTracked(1, labels: ["hd", "tv"]), mkTracked(2, labels: ["tv"]), mkTracked(3)])
    try t.expectEqual(groups, [.init(value: "hd", count: 1), .init(value: "tv", count: 2)])
}

await t.test("Label filter: one label, or torrents without any") {
    let tagged = mkTracked(1, labels: ["tv"]), empty = mkTracked(2, labels: []), missing = mkTracked(3)
    try t.expect(LabelFilter.label("tv").matches(tagged), "label matches")
    try t.expect(!LabelFilter.label("tv").matches(empty), "label needs the label")
    try t.expect(!LabelFilter.unlabeled.matches(tagged), "labelled is not unlabeled")
    try t.expect(LabelFilter.unlabeled.matches(empty), "empty list is unlabeled")
    try t.expect(LabelFilter.unlabeled.matches(missing), "missing field is unlabeled")
    try t.expectEqual(SidebarGroups.unlabeledCount([tagged, empty, missing]), 2)
    try t.expectEqual(LabelFilter.label("tv").label, "tv")
    try t.expectEqual(LabelFilter.unlabeled.label, nil)
}

print("\nUpdate check / usage ping")

await t.test("AppVersion compares numerically, component by component") {
    try t.expect(AppVersion.isNewer("0.1.10", than: "0.1.9"), "0.1.10 > 0.1.9")
    try t.expect(AppVersion.isNewer("0.2", than: "0.1.9"), "0.2 > 0.1.9")
    try t.expect(!AppVersion.isNewer("0.1.9", than: "0.1.9"), "equal is not newer")
    try t.expect(!AppVersion.isNewer("0.1.8", than: "0.1.9"), "older is not newer")
    try t.expect(!AppVersion.isNewer("0.1.9.0", than: "0.1.9"), "missing component counts as 0")
    try t.expect(!AppVersion.isNewer("0.1.9-beta", than: "0.1.9"), "pre-release suffix ignored")
}

await t.test("ReleaseInfo decodes GitHub's latest-release JSON; update offered unless skipped") {
    let json = #"{"tag_name":"v0.2.0","html_url":"https://github.com/epaxpax/transmission-remote-gui/releases/tag/v0.2.0","draft":false}"#
    let r = try JSONDecoder().decode(ReleaseInfo.self, from: Data(json.utf8))
    try t.expectEqual(r.version, "0.2.0")
    try t.expect(UpdateCheck.shouldOffer(r, current: "0.1.9", skipped: nil), "newer → offer")
    try t.expect(!UpdateCheck.shouldOffer(r, current: "0.1.9", skipped: "0.2.0"), "skipped → no offer")
    try t.expect(!UpdateCheck.shouldOffer(r, current: "0.2.0", skipped: nil), "same → no offer")
}

await t.test("Update check is due once a day") {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    try t.expect(UpdateCheck.isDue(lastCheck: nil, now: now), "never checked → due")
    try t.expect(!UpdateCheck.isDue(lastCheck: now.addingTimeInterval(-3600), now: now), "1 h ago → not due")
    try t.expect(UpdateCheck.isDue(lastCheck: now.addingTimeInterval(-25 * 3600), now: now), "25 h ago → due")
}

await t.test("Usage ping path carries only versions (daemon as major.minor)") {
    try t.expectEqual(UsagePing.path(appVersion: "0.1.9", macOSMajor: 15, daemonVersion: "4.1.3 (a1b2c3d)"),
                      "/app/0.1.9/macos-15/tr-4.1")
    try t.expectEqual(UsagePing.path(appVersion: "0.1.9", macOSMajor: 14, daemonVersion: "3.00 (bb6b5a062e)"),
                      "/app/0.1.9/macos-14/tr-3.00")
    try t.expectEqual(UsagePing.path(appVersion: "0.1.9", macOSMajor: 26, daemonVersion: nil), "/app/0.1.9/macos-26/tr-none")
    try t.expectEqual(UsagePing.path(appVersion: "0/../x?", macOSMajor: 26, daemonVersion: "garbage"),
                      "/app/0..x/macos-26/tr-none")
    let url = UsagePing.url(path: "/app/0.1.9/macos-15/tr-4.1")
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    try t.expectEqual(items.first { $0.name == "p" }?.value, "/app/0.1.9/macos-15/tr-4.1")
    try t.expectEqual(Set(items.map(\.name)), ["p", "rnd"])   // nothing else leaves the machine
}

await t.test("Usage ping is due at most once per calendar day") {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    let morning = Date(timeIntervalSince1970: TimeInterval(1_800_000_000 / 86_400 * 86_400 + 8 * 3600))   // 08:00 UTC
    try t.expect(UsagePing.isDue(lastPing: nil, now: morning, calendar: cal), "never → due")
    try t.expect(!UsagePing.isDue(lastPing: morning, now: morning.addingTimeInterval(10 * 3600), calendar: cal), "same day → not due")
    try t.expect(UsagePing.isDue(lastPing: morning, now: morning.addingTimeInterval(17 * 3600), calendar: cal), "next day → due")
}

print("\nTorrentSort (fast sorting)")

await t.test("Folder and uploaded columns sort through TorrentSort") {
    var a = Torrent(id: 1); a.downloadDir = "/data/tv10"; a.uploadedEver = 5
    var b = Torrent(id: 2); b.downloadDir = "/data/tv9"; b.uploadedEver = 50
    let byFolder = TorrentSort.apply([a, b], [KeyPathComparator(\Torrent.folderText, order: .forward)])
    try t.expectEqual(byFolder.map(\.id), [2, 1])   // natural: tv9 < tv10
    let byUp = TorrentSort.apply([a, b], [KeyPathComparator(\Torrent.uploadedSortKey, order: .reverse)])
    try t.expectEqual(byUp.map(\.id), [2, 1])
}

func mkTorrent(_ id: Int, name: String, size: Int? = nil, added: Int? = nil, eta: Int? = nil) -> Torrent {
    var t = Torrent(id: id); t.name = name; t.sizeWhenDone = size; t.addedDate = added; t.eta = eta; return t
}

await t.test("Natural (Finder-like) sorting by name: file2 < file10") {
    let items = [mkTorrent(1, name: "file10"), mkTorrent(2, name: "file2"), mkTorrent(3, name: "file1")]
    let sorted = TorrentSort.apply(items, [KeyPathComparator(\.displayName, order: .forward)])
    try t.expectEqual(sorted.map(\.id), [3, 2, 1]) // file1, file2, file10
}

await t.test("Descending by size") {
    let items = [mkTorrent(1, name: "a", size: 100), mkTorrent(2, name: "b", size: 900), mkTorrent(3, name: "c", size: 500)]
    let sorted = TorrentSort.apply(items, [KeyPathComparator(\.sizeSortKey, order: .reverse)])
    try t.expectEqual(sorted.map(\.id), [2, 3, 1])
}

await t.test("Added date descending (newest first)") {
    let items = [mkTorrent(1, name: "a", added: 1000), mkTorrent(2, name: "b", added: 3000), mkTorrent(3, name: "c", added: 2000)]
    let sorted = TorrentSort.apply(items, [KeyPathComparator(\.addedDateSortKey, order: .reverse)])
    try t.expectEqual(sorted.map(\.id), [2, 3, 1])
}

await t.test("Last activity descending — never active goes to the end") {
    var a = mkTorrent(1, name: "a"); a.activityDate = 1000
    var b = mkTorrent(2, name: "b"); b.activityDate = 0
    var c = mkTorrent(3, name: "c"); c.activityDate = 3000
    let sorted = TorrentSort.apply([a, b, c], [KeyPathComparator(\.activityDateSortKey, order: .reverse)])
    try t.expectEqual(sorted.map(\.id), [3, 1, 2])
    try t.expect(b.activityDateValue == nil, "activityDate 0 should display as never")
}

await t.test("Ascending by ETA — unknown goes to the end") {
    let items = [mkTorrent(1, name: "a", eta: 500), mkTorrent(2, name: "b", eta: -1), mkTorrent(3, name: "c", eta: 100)]
    let sorted = TorrentSort.apply(items, [KeyPathComparator(\.etaSortKey, order: .forward)])
    try t.expectEqual(sorted.map(\.id), [3, 1, 2]) // 100, 500, unknown
}

await t.test("Order is unchanged with empty sort") {
    let items = [mkTorrent(3, name: "c"), mkTorrent(1, name: "a")]
    try t.expectEqual(TorrentSort.apply(items, []).map(\.id), [3, 1])
}

print("\nServerConfig URL")

await t.test("Plain host + HTTPS toggle produces the correct URL") {
    let c = ServerConfig(host: "torrent.example.com", port: 443, useHTTPS: true)
    try t.expectEqual(c.url?.absoluteString, "https://torrent.example.com:443/transmission/rpc")
}

await t.test("Strips a https:// prefix typed into the host field") {
    let c = ServerConfig(host: "https://torrent.example.com", port: 443, useHTTPS: true)
    try t.expectEqual(c.url?.absoluteString, "https://torrent.example.com:443/transmission/rpc")
}

await t.test("An explicit scheme in the host overrides the toggle") {
    // useHTTPS=false, but the host has https:// → the result should be https
    let c = ServerConfig(host: "https://torrent.example.com", port: 443, useHTTPS: false)
    try t.expectEqual(c.url?.scheme, "https")
}

await t.test("Trims a path that strayed into the host field") {
    let c = ServerConfig(host: "torrent.example.com/transmission/rpc", port: 443, useHTTPS: true)
    try t.expectEqual(c.url?.host, "torrent.example.com")
    try t.expectEqual(c.url?.absoluteString, "https://torrent.example.com:443/transmission/rpc")
}

await t.test("A port typed into the host field overrides the port field") {
    let c = ServerConfig(host: "example.com:9092", port: 9091)
    try t.expectEqual(c.url?.absoluteString, "http://example.com:9092/transmission/rpc")
    let full = ServerConfig(host: "https://example.com:8443/transmission/web/", port: 9091)
    try t.expectEqual(full.url?.absoluteString, "https://example.com:8443/transmission/rpc")
}

await t.test("IPv6 hosts work bare and bracketed (with or without port)") {
    try t.expectEqual(ServerConfig(host: "::1", port: 9091).url?.absoluteString, "http://[::1]:9091/transmission/rpc")
    try t.expectEqual(ServerConfig(host: "[::1]", port: 9091).url?.absoluteString, "http://[::1]:9091/transmission/rpc")
    try t.expectEqual(ServerConfig(host: "[fd00::5]:9092", port: 9091).url?.absoluteString, "http://[fd00::5]:9092/transmission/rpc")
}

await t.test("An RPC path without a leading slash still yields a URL") {
    let c = ServerConfig(host: "example.com", port: 9091, path: "transmission/rpc")
    try t.expectEqual(c.url?.absoluteString, "http://example.com:9091/transmission/rpc")
}

print("\nSession settings")

await t.test("An empty SessionSetArgs sends no fields at all") {
    let data = try JSONEncoder().encode(SessionSetArgs())
    let json = try t.unwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    try t.expect(json.isEmpty, "empty args → empty JSON object")
}

await t.test("SessionSetArgs sends only the set fields, with the correct kebab-case key") {
    var args = SessionSetArgs()
    args.peerLimitGlobal = 300
    args.dhtEnabled = false
    let data = try JSONEncoder().encode(args)
    let json = try t.unwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    try t.expectEqual(json.count, 2)
    try t.expectEqual(json["peer-limit-global"] as? Int, 300)
    try t.expectEqual(json["dht-enabled"] as? Bool, false)
}

await t.test("SessionSetArgs sends the seed-ratio fields in camelCase") {
    var args = SessionSetArgs()
    args.seedRatioLimit = 2.5
    args.seedRatioLimited = true
    let data = try JSONEncoder().encode(args)
    let json = try t.unwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    try t.expectEqual(json["seedRatioLimit"] as? Double, 2.5)
    try t.expectEqual(json["seedRatioLimited"] as? Bool, true)
    try t.expect(json["seed-ratio-limit"] == nil, "must not go out in kebab-case")
}

await t.test("SessionInfo decodes the new session-get fields") {
    let jsonStr = #"{"peer-limit-global":240,"peer-limit-per-torrent":60,"dht-enabled":true,"pex-enabled":false,"seedRatioLimit":1.75,"seedRatioLimited":true,"incomplete-dir":"/tmp/inc","download-queue-size":7,"encryption":"required"}"#
    let info = try JSONDecoder().decode(SessionInfo.self, from: Data(jsonStr.utf8))
    try t.expectEqual(info.peerLimitGlobal, 240)
    try t.expectEqual(info.peerLimitPerTorrent, 60)
    try t.expectEqual(info.dhtEnabled, true)
    try t.expectEqual(info.pexEnabled, false)
    try t.expectEqual(info.seedRatioLimit, 1.75)
    try t.expectEqual(info.seedRatioLimited, true)
    try t.expectEqual(info.incompleteDir, "/tmp/inc")
    try t.expectEqual(info.downloadQueueSize, 7)
    try t.expect(info.encryptionValue == .required, "encryption enum conversion")
}

print("\nRSS parsing")

await t.test("RSSParser extracts RSS 2.0 items (magnet link + enclosure fallback + guid)") {
    let xml = #"""
    <?xml version="1.0"?>
    <rss version="2.0"><channel><title>Feed</title>
    <item><title>Movie.2025.1080p</title><link>magnet:?xt=urn:btih:abc</link><guid>g1</guid></item>
    <item><title>Show.S01E01</title><enclosure url="https://x/t.torrent"/><guid>g2</guid></item>
    </channel></rss>
    """#
    let items = RSSParser.parse(Data(xml.utf8))
    try t.expectEqual(items.count, 2)
    try t.expectEqual(items[0].title, "Movie.2025.1080p")
    try t.expectEqual(items[0].link, "magnet:?xt=urn:btih:abc")
    try t.expectEqual(items[0].guid, "g1")
    try t.expectEqual(items[1].link, "https://x/t.torrent")   // enclosure URL used when <link> is absent
}

await t.test("RSSParser handles Atom entries (link href + id)") {
    let xml = #"""
    <?xml version="1.0"?>
    <feed><entry><title>Atom.Item</title><link href="magnet:?xt=urn:btih:xyz"/><id>a1</id></entry></feed>
    """#
    let items = RSSParser.parse(Data(xml.utf8))
    try t.expectEqual(items.count, 1)
    try t.expectEqual(items[0].link, "magnet:?xt=urn:btih:xyz")
    try t.expectEqual(items[0].guid, "a1")
}

await t.test("RSSParser prefers the enclosure over a web-page <link>, but not over a magnet") {
    let xml = #"""
    <?xml version="1.0"?>
    <rss version="2.0"><channel><title>Feed</title>
    <item><title>Page.Link</title><link>https://site/details/1</link><enclosure url="https://site/1.torrent"/></item>
    <item><title>Magnet.Link</title><link>magnet:?xt=urn:btih:m</link><enclosure url="https://site/2.torrent"/></item>
    <item><title>Only.Page</title><link>https://site/3.torrent</link></item>
    </channel></rss>
    """#
    let items = RSSParser.parse(Data(xml.utf8))
    try t.expectEqual(items.map(\.link), ["https://site/1.torrent", "magnet:?xt=urn:btih:m", "https://site/3.torrent"])
}

await t.test("RSSParser takes Atom rel=enclosure over the alternate (web page) link") {
    let xml = #"""
    <?xml version="1.0"?>
    <feed><entry><title>Atom.Rel</title>
    <link rel="alternate" href="https://site/page"/><link rel="enclosure" href="https://site/a.torrent"/>
    <id>a2</id></entry></feed>
    """#
    let items = RSSParser.parse(Data(xml.utf8))
    try t.expectEqual(items.first?.link, "https://site/a.torrent")
}

print("\ntorrent-set-location")

await t.test("torrentSetLocation sends the new location and asks the daemon to move the data") {
    MockURLProtocol.reset()
    MockURLProtocol.handler = { _, _ in (200, [:], #"{"result":"success","arguments":{},"tag":0}"#.data(using: .utf8)!) }
    try await makeClient().torrentSetLocation(ids: .ids([.id(7), .id(9)]), location: "/mnt/data/movies", move: true)
    let body = try t.unwrap(MockURLProtocol.lastBodies.last)
    let json = try t.unwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    try t.expectEqual(json["method"] as? String, "torrent-set-location")
    let args = try t.unwrap(json["arguments"] as? [String: Any])
    try t.expectEqual(args["ids"] as? [Int], [7, 9])
    try t.expectEqual(args["location"] as? String, "/mnt/data/movies")
    try t.expectEqual(args["move"] as? Bool, true)
}

await t.test("torrentSetLocation can register a new location without moving the files") {
    MockURLProtocol.reset()
    MockURLProtocol.handler = { _, _ in (200, [:], #"{"result":"success","arguments":{},"tag":0}"#.data(using: .utf8)!) }
    try await makeClient().torrentSetLocation(ids: .ids([.id(1)]), location: "/tank/done", move: false)
    let body = try t.unwrap(MockURLProtocol.lastBodies.last)
    let json = try t.unwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    let args = try t.unwrap(json["arguments"] as? [String: Any])
    try t.expectEqual(args["move"] as? Bool, false)
}

await t.test("torrentSetLocation refuses .all and an empty id list without sending anything") {
    // An omitted ids key means "every torrent" to the daemon — relocating a whole
    // library must never be reachable by accident.
    for ids in [RPCIds.all, .recentlyActive, .ids([])] {
        MockURLProtocol.reset()
        MockURLProtocol.handler = { _, _ in (200, [:], #"{"result":"success","arguments":{},"tag":0}"#.data(using: .utf8)!) }
        var threw = false
        do { try await makeClient().torrentSetLocation(ids: ids, location: "/tank", move: true) }
        catch is RPCError { threw = true }
        try t.expect(threw, "\(ids) must be rejected")
        try t.expectEqual(MockURLProtocol.requestCount, 0)
    }
}

await t.test("torrentSetLocation encodes hash identifiers as strings") {
    MockURLProtocol.reset()
    MockURLProtocol.handler = { _, _ in (200, [:], #"{"result":"success","arguments":{},"tag":0}"#.data(using: .utf8)!) }
    try await makeClient().torrentSetLocation(ids: .ids([.hash("abc123")]), location: "/tank", move: true)
    let body = try t.unwrap(MockURLProtocol.lastBodies.last)
    let json = try t.unwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    let args = try t.unwrap(json["arguments"] as? [String: Any])
    try t.expectEqual(args["ids"] as? [String], ["abc123"])
}

await t.test("torrentSetLocation throws on a non-success result") {
    MockURLProtocol.reset()
    MockURLProtocol.handler = { _, _ in (200, [:], #"{"result":"no such directory","arguments":{},"tag":0}"#.data(using: .utf8)!) }
    var threw = false
    do { try await makeClient().torrentSetLocation(ids: .ids([.id(1)]), location: "/nope", move: true) }
    catch is RPCError { threw = true }
    try t.expect(threw, "it should have thrown an RPCError")
}

print("\ntorrent-rename-path")

await t.test("torrentRenamePath sends a single id with the old path and the new name") {
    MockURLProtocol.reset()
    MockURLProtocol.handler = { _, _ in (200, [:], #"{"result":"success","arguments":{"id":3,"path":"Old","name":"New"},"tag":0}"#.data(using: .utf8)!) }
    try await makeClient().torrentRenamePath(id: 3, path: "Old", name: "New")
    let body = try t.unwrap(MockURLProtocol.lastBodies.last)
    let json = try t.unwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    try t.expectEqual(json["method"] as? String, "torrent-rename-path")
    let args = try t.unwrap(json["arguments"] as? [String: Any])
    try t.expectEqual(args["ids"] as? [Int], [3])
    try t.expectEqual(args["path"] as? String, "Old")
    try t.expectEqual(args["name"] as? String, "New")
    try t.expect(args["id"] == nil, "the classic daemon wants an ids array, not a singular id")
}

await t.test("torrentRenamePath throws on a non-success result") {
    MockURLProtocol.reset()
    MockURLProtocol.handler = { _, _ in (200, [:], #"{"result":"invalid argument","arguments":{},"tag":0}"#.data(using: .utf8)!) }
    var threw = false
    do { try await makeClient().torrentRenamePath(id: 1, path: "A", name: "B") }
    catch is RPCError { threw = true }
    try t.expect(threw, "it should have thrown an RPCError")
}

print("\nContext menu rules")

await t.test("targetRows keeps the whole selection when the click lands inside it") {
    let selection = IndexSet([1, 2, 5])
    try t.expectEqual(TorrentRowMenu.targetRows(clicked: 2, selection: selection), selection)
}

await t.test("targetRows targets only the clicked row when it is outside the selection") {
    try t.expectEqual(TorrentRowMenu.targetRows(clicked: 7, selection: IndexSet([1, 2])), IndexSet(integer: 7))
}

await t.test("targetRows targets the clicked row when nothing is selected") {
    try t.expectEqual(TorrentRowMenu.targetRows(clicked: 0, selection: IndexSet()), IndexSet(integer: 0))
}

await t.test("targetRows targets nothing when the click misses every row") {
    try t.expect(TorrentRowMenu.targetRows(clicked: -1, selection: IndexSet([1])).isEmpty,
                 "no menu on empty space")
}

await t.test("Every command is disabled without a target") {
    for command in TorrentRowCommand.allCases {
        try t.expect(!TorrentRowMenu.isEnabled(command, for: []), "\(command) must be disabled")
    }
}

await t.test("Start is offered for stopped torrents, Stop for running ones") {
    var stopped = Torrent(id: 1); stopped.status = Torrent.Status.stopped.rawValue
    var running = Torrent(id: 2); running.status = Torrent.Status.downloading.rawValue
    try t.expect(TorrentRowMenu.isEnabled(.start, for: [stopped]), "stopped -> start")
    try t.expect(!TorrentRowMenu.isEnabled(.stop, for: [stopped]), "stopped -> no stop")
    try t.expect(TorrentRowMenu.isEnabled(.stop, for: [running]), "running -> stop")
    try t.expect(!TorrentRowMenu.isEnabled(.start, for: [running]), "running -> no start")
    try t.expect(TorrentRowMenu.isEnabled(.start, for: [stopped, running]), "mixed -> start")
    try t.expect(TorrentRowMenu.isEnabled(.stop, for: [stopped, running]), "mixed -> stop")
}

await t.test("Rename is limited to a single named torrent") {
    var a = Torrent(id: 1); a.name = "A"
    var b = Torrent(id: 2); b.name = "B"
    let unnamed = Torrent(id: 3)
    try t.expect(TorrentRowMenu.isEnabled(.rename, for: [a]), "one torrent -> rename")
    try t.expect(!TorrentRowMenu.isEnabled(.rename, for: [a, b]), "torrent-rename-path takes a single id")
    try t.expect(!TorrentRowMenu.isEnabled(.rename, for: [unnamed]), "without a name there is no path to rename")
}

await t.test("Copying needs the underlying field, the remaining commands only need a target") {
    var withHash = Torrent(id: 1); withHash.name = "A"; withHash.hashString = "abc"
    var noHash = Torrent(id: 2); noHash.name = "B"
    let bare = Torrent(id: 3)
    try t.expect(TorrentRowMenu.isEnabled(.copyHash, for: [withHash]), "hash present -> enabled")
    try t.expect(!TorrentRowMenu.isEnabled(.copyHash, for: [noHash]), "no hash -> disabled")
    try t.expect(!TorrentRowMenu.isEnabled(.copyName, for: [bare]), "no name -> disabled")
    for command in [TorrentRowCommand.move, .removeKeepData, .removeWithData] {
        try t.expect(TorrentRowMenu.isEnabled(command, for: [bare]), "\(command) only needs a target")
    }
}

await t.test("sanitizedName trims, rejects empty names and path separators") {
    try t.expectEqual(TorrentRowMenu.sanitizedName("  Ubuntu 24.04  "), "Ubuntu 24.04")
    try t.expect(TorrentRowMenu.sanitizedName("   ") == nil, "an empty name is invalid")
    try t.expect(TorrentRowMenu.sanitizedName("a/b") == nil, "a rename cannot contain a path separator")
}

await t.test("sanitizedLocation trims and rejects an empty path") {
    try t.expectEqual(TorrentRowMenu.sanitizedLocation(" /mnt/data "), "/mnt/data")
    try t.expect(TorrentRowMenu.sanitizedLocation("   ") == nil, "an empty location is invalid")
}

print("\nContext menu layout")

await t.test("Every command appears in the menu layout exactly once") {
    let listed = TorrentRowMenu.layout.map(\.command)
    try t.expectEqual(Set(listed), Set(TorrentRowCommand.allCases))
    try t.expectEqual(listed.count, TorrentRowCommand.allCases.count)
}

await t.test("The layout does not end with a separator") {
    let last = try t.unwrap(TorrentRowMenu.layout.last)
    try t.expect(!last.separatorAfter, "a trailing separator draws an empty strip at the menu's bottom")
}

await t.test("Every layout entry has a title key") {
    for entry in TorrentRowMenu.layout {
        try t.expect(!entry.titleKey.isEmpty, "\(entry.command) has no title")
    }
}

print("\nRow to torrent mapping")

await t.test("targets maps row indices to torrents in row order") {
    let torrents = [Torrent(id: 10), Torrent(id: 11), Torrent(id: 12)]
    let picked = TorrentRowMenu.targets(rows: IndexSet([0, 2]), in: torrents)
    try t.expectEqual(picked.map(\.id), [10, 12])
}

await t.test("targets drops rows the current snapshot no longer has") {
    // The list is refreshed by polling, so a captured row index can outlive its data.
    let torrents = [Torrent(id: 10), Torrent(id: 11)]
    let picked = TorrentRowMenu.targets(rows: IndexSet([1, 40]), in: torrents)
    try t.expectEqual(picked.map(\.id), [11])
}

await t.test("targets returns nothing when every row is gone") {
    try t.expect(TorrentRowMenu.targets(rows: IndexSet([5, 6]), in: [Torrent(id: 1)]).isEmpty,
                 "a fully stale selection must produce no command targets")
}

print("\nCommand enablement — states")

await t.test("Queued torrents count as running for Start/Stop") {
    var queuedDown = Torrent(id: 1); queuedDown.status = Torrent.Status.queuedToDownload.rawValue
    var queuedSeed = Torrent(id: 2); queuedSeed.status = Torrent.Status.queuedToSeed.rawValue
    for torrent in [queuedDown, queuedSeed] {
        try t.expect(TorrentRowMenu.isEnabled(.stop, for: [torrent]), "queued -> stoppable")
        try t.expect(!TorrentRowMenu.isEnabled(.start, for: [torrent]), "queued -> already started")
    }
}

await t.test("Verify is disabled while the torrent is already being checked") {
    var verifying = Torrent(id: 1); verifying.status = Torrent.Status.verifying.rawValue
    var queued = Torrent(id: 2); queued.status = Torrent.Status.queuedToVerify.rawValue
    var stopped = Torrent(id: 3); stopped.status = Torrent.Status.stopped.rawValue
    try t.expect(!TorrentRowMenu.isEnabled(.verify, for: [verifying]), "already verifying")
    try t.expect(!TorrentRowMenu.isEnabled(.verify, for: [queued]), "already queued to verify")
    try t.expect(TorrentRowMenu.isEnabled(.verify, for: [stopped]), "stopped -> verifiable")
    try t.expect(TorrentRowMenu.isEnabled(.verify, for: [verifying, stopped]), "mixed -> offer it")
}

await t.test("Reannounce needs at least one running torrent") {
    var stopped = Torrent(id: 1); stopped.status = Torrent.Status.stopped.rawValue
    var seeding = Torrent(id: 2); seeding.status = Torrent.Status.seeding.rawValue
    try t.expect(!TorrentRowMenu.isEnabled(.reannounce, for: [stopped]), "stopped -> no announce to refresh")
    try t.expect(TorrentRowMenu.isEnabled(.reannounce, for: [seeding]), "seeding -> reannounce")
    try t.expect(TorrentRowMenu.isEnabled(.reannounce, for: [stopped, seeding]), "mixed -> offer it")
}

await t.test("An empty name blocks Rename and Copy name just like a missing one") {
    var blank = Torrent(id: 1); blank.name = ""
    try t.expect(!TorrentRowMenu.isEnabled(.rename, for: [blank]), "empty name -> nothing to rename")
    try t.expect(!TorrentRowMenu.isEnabled(.copyName, for: [blank]), "empty name -> nothing to copy")
}

await t.test("An empty hash blocks Copy hash") {
    var blank = Torrent(id: 1); blank.hashString = ""
    try t.expect(!TorrentRowMenu.isEnabled(.copyHash, for: [blank]), "empty hash -> nothing to copy")
}

print("\nInput validation")

await t.test("sanitizedName rejects path separators and traversal shapes") {
    for bad in ["", "   ", "a/b", "a/b/c", "/abs", "a\\b", ".", "..", " .. "] {
        try t.expect(TorrentRowMenu.sanitizedName(bad) == nil, "\(bad.debugDescription) must be rejected")
    }
}

await t.test("sanitizedName rejects the unchanged name") {
    try t.expect(TorrentRowMenu.sanitizedName("Ubuntu", current: "Ubuntu") == nil,
                 "renaming to the same value is a wasted round trip")
    try t.expect(TorrentRowMenu.sanitizedName("  Ubuntu  ", current: "Ubuntu") == nil,
                 "whitespace alone is not a change")
    try t.expectEqual(TorrentRowMenu.sanitizedName("Ubuntu 2", current: "Ubuntu"), "Ubuntu 2")
}

await t.test("sanitizedName keeps accented and non-ASCII names") {
    try t.expectEqual(TorrentRowMenu.sanitizedName("Árvíztűrő tükörfúrógép"), "Árvíztűrő tükörfúrógép")
    try t.expectEqual(TorrentRowMenu.sanitizedName(" 日本語 🎬 "), "日本語 🎬")
}

await t.test("sanitizedLocation rejects relative and tilde paths") {
    for bad in ["", "   ", "backups", "./backups", "../up", "~/Downloads", "~"] {
        try t.expect(TorrentRowMenu.sanitizedLocation(bad) == nil, "\(bad.debugDescription) must be rejected")
    }
}

await t.test("sanitizedLocation accepts POSIX and Windows absolute paths") {
    try t.expectEqual(TorrentRowMenu.sanitizedLocation(" /mnt/data "), "/mnt/data")
    try t.expectEqual(TorrentRowMenu.sanitizedLocation("/mnt/data/"), "/mnt/data/")
    // The client is macOS-only, the daemon is not.
    try t.expectEqual(TorrentRowMenu.sanitizedLocation("C:\\Downloads"), "C:\\Downloads")
    try t.expectEqual(TorrentRowMenu.sanitizedLocation("D:/media"), "D:/media")
}

print("\nIncoming torrents (Open With / magnet)")

await t.test("A .torrent file URL is a file, any other file is rejected") {
    try t.expect(IncomingTorrent.classify(URL(fileURLWithPath: "/tmp/Ubuntu.TORRENT")) == .file(URL(fileURLWithPath: "/tmp/Ubuntu.TORRENT")), ".torrent should be a file")
    try t.expect(IncomingTorrent.classify(URL(fileURLWithPath: "/tmp/notes.txt")) == nil, ".txt must be rejected")
}

await t.test("Magnet and http(s) URLs are links, other schemes are rejected") {
    let magnet = "magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567&dn=x"
    try t.expect(IncomingTorrent.classify(URL(string: magnet)!) == .link(magnet), "magnet should be a link")
    try t.expect(IncomingTorrent.classify(URL(string: "https://example.com/a.torrent")!) == .link("https://example.com/a.torrent"), "https should be a link")
    try t.expect(IncomingTorrent.classify(URL(string: "ftp://example.com/a.torrent")!) == nil, "ftp must be rejected")
}

await t.test("Dragged text: trimmed magnet is accepted, plain text is not") {
    try t.expect(IncomingTorrent.classify(text: "  magnet:?xt=urn:btih:abc\n") == .link("magnet:?xt=urn:btih:abc"), "trimmed magnet")
    try t.expect(IncomingTorrent.classify(text: "hello world") == nil, "plain text must be rejected")
}

await t.test("Queue keeps order, drops duplicates and drains exactly once") {
    var q = IncomingQueue()
    q.enqueue([.link("magnet:?a"), .link("magnet:?b")])
    q.enqueue([.link("magnet:?a"), .file(URL(fileURLWithPath: "/tmp/x.torrent"))])
    try t.expectEqual(q.drain(), [.link("magnet:?a"), .link("magnet:?b"), .file(URL(fileURLWithPath: "/tmp/x.torrent"))])
    try t.expectEqual(q.drain(), [])
}

await t.test("Confirmation queue takes one torrent at a time and leaves the rest pending") {
    var q = IncomingQueue()
    let file = IncomingTorrent.file(URL(fileURLWithPath: "/tmp/confirm.torrent"))
    q.enqueue([file, .link("magnet:?a"), file])
    try t.expectEqual(q.popFirst(), file)
    try t.expectEqual(q.pending, [.link("magnet:?a")])
    try t.expectEqual(q.popFirst(), .link("magnet:?a"))
    try t.expectEqual(q.popFirst(), nil)
    q.enqueue([file])
    _ = q.drain() // switching servers discards queued confirmations
    try t.expectEqual(q.popFirst(), nil)
}

print("\nTracker + rule-mezők dekódolása")

await t.test("Tracker matchHosts a sitename-et ÉS az announce hostot is kínálja (4.0+)") {
    let json = #"{"id":0,"announce":"http://tracker.example.org:6969/announce","sitename":"example","tier":0}"#
    let tr = try JSONDecoder().decode(Tracker.self, from: Data(json.utf8))
    try t.expectEqual(tr.matchHosts, ["example", "tracker.example.org"])
}

await t.test("Tracker matchHosts az announce hostjából származtat, ha nincs sitename (3.x)") {
    let json = #"{"id":0,"announce":"http://tracker.example.org:6969/announce","tier":0}"#
    let tr = try JSONDecoder().decode(Tracker.self, from: Data(json.utf8))
    try t.expectEqual(tr.matchHosts, ["tracker.example.org"])
}

await t.test("Tracker matchHosts üres, ha az announce értelmezhetetlen és nincs sitename") {
    let tr = try JSONDecoder().decode(Tracker.self, from: Data(#"{"announce":"nem-url"}"#.utf8))
    try t.expect(tr.matchHosts.isEmpty, "hosztolhatatlan announce, sitename nélkül -> üres")
}

await t.test("Tracker matchHosts a sitename-et akkor is adja, ha az announce értelmezhetetlen") {
    let tr = try JSONDecoder().decode(Tracker.self, from: Data(#"{"announce":"nem-url","sitename":"example"}"#.utf8))
    try t.expectEqual(tr.matchHosts, ["example"])
}

await t.test("Torrent dekódolja a trackers tömböt és a seed-limit mezőket") {
    let json = #"{"id":1,"trackers":[{"announce":"http://a.org/announce"}],"seedRatioLimit":2.5,"seedRatioMode":1,"seedIdleLimit":30,"seedIdleMode":1}"#
    let tor = try JSONDecoder().decode(Torrent.self, from: Data(json.utf8))
    try t.expectEqual(tor.trackers?.count, 1)
    try t.expectEqual(tor.seedRatioLimit, 2.5)
    try t.expectEqual(tor.seedRatioMode, 1)
    try t.expectEqual(tor.seedIdleLimit, 30)
    try t.expectEqual(tor.seedIdleMode, 1)
}

await t.test("torrent-set kiküldi a seed ratio/idle párokat a helyes kulcsokkal") {
    MockURLProtocol.reset()
    MockURLProtocol.handler = { _, _ in (200, [:], #"{"result":"success","arguments":{},"tag":0}"#.data(using: .utf8)!) }
    var args = TorrentSetArgs(ids: .ids([.id(1)]))
    args.seedRatioLimit = 2.5
    args.seedRatioMode = 1
    args.seedIdleLimit = 30
    args.seedIdleMode = 1
    try await makeClient().torrentSet(args)
    let body = try t.unwrap(MockURLProtocol.lastBodies.last)
    let json = try t.unwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    let a = try t.unwrap(json["arguments"] as? [String: Any])
    try t.expectEqual(a["seedRatioLimit"] as? Double, 2.5)
    try t.expectEqual(a["seedRatioMode"] as? Int, 1)
    try t.expectEqual(a["seedIdleLimit"] as? Int, 30)
    try t.expectEqual(a["seedIdleMode"] as? Int, 1)
}

await t.test("ruleInputs tartalmaz minden mezőt, amit az összehasonlításhoz olvasunk") {
    for field in ["id", "hashString", "name", "status", "labels", "trackers",
                  "seedRatioLimit", "seedRatioMode", "seedIdleLimit", "seedIdleMode",
                  "uploadLimit", "uploadLimited", "downloadLimit", "downloadLimited"] {
        try t.expect(TorrentFields.ruleInputs.contains(field), "\(field) hiányzik a ruleInputs-ból")
    }
}

print("\nSzabály-feltételek illesztése")

await t.test("textMatches: részszöveg, kis/nagybetű-független") {
    try t.expect(RuleMatcher.textMatches("Ubuntu 24.04 LTS", pattern: "ubuntu"), "részszöveg")
    try t.expect(!RuleMatcher.textMatches("Ubuntu", pattern: "debian"), "nem illeszkedő")
}

await t.test("textMatches: /regex/ alak") {
    try t.expect(RuleMatcher.textMatches("Show.S01E05.1080p", pattern: "/S\\d+E\\d+/"), "regex")
    try t.expect(!RuleMatcher.textMatches("Film.2024", pattern: "/S\\d+E\\d+/"), "nem illeszkedő regex")
}

await t.test("textMatches: hibás regex nem omlik össze, csak nem illeszkedik") {
    try t.expect(!RuleMatcher.textMatches("bármi", pattern: "/[/"), "hibás regex -> false")
}

await t.test("textMatches: üres minta soha nem illeszkedik") {
    try t.expect(!RuleMatcher.textMatches("bármi", pattern: "   "), "üres minta -> false")
}

await t.test("trackerHost részszövegre illeszt, hogy az x.org fogja a tracker.x.org-ot is") {
    let tor = Torrent(id: 1)
    try t.expect(RuleMatcher.matches(.trackerHost("x.org"), torrent: tor, trackerHosts: ["tracker.x.org"]), "részszöveg")
    try t.expect(RuleMatcher.matches(.trackerHost("X.ORG"), torrent: tor, trackerHosts: ["tracker.x.org"]), "kis/nagybetű")
    try t.expect(!RuleMatcher.matches(.trackerHost("y.org"), torrent: tor, trackerHosts: ["tracker.x.org"]), "más tracker")
}

await t.test("trackerHost illeszkedik, ha a torrent BÁRMELYIK trackere stimmel") {
    let tor = Torrent(id: 1)
    try t.expect(RuleMatcher.matches(.trackerHost("b.org"), torrent: tor, trackerHosts: ["a.org", "b.org"]), "több tracker")
}

await t.test("label pontos egyezés, nem részszöveg") {
    var tor = Torrent(id: 1); tor.labels = ["film"]
    try t.expect(RuleMatcher.matches(.label("film"), torrent: tor, trackerHosts: []), "pontos")
    try t.expect(RuleMatcher.matches(.label("FILM"), torrent: tor, trackerHosts: []), "kis/nagybetű-független")
    try t.expect(!RuleMatcher.matches(.label("fil"), torrent: tor, trackerHosts: []), "részszöveg NEM illeszthet")
}

await t.test("namePattern a torrent nevére illeszt, név nélkül nem illeszkedik") {
    var tor = Torrent(id: 1); tor.name = "Ubuntu 24.04"
    try t.expect(RuleMatcher.matches(.namePattern("ubuntu"), torrent: tor, trackerHosts: []), "név")
    try t.expect(!RuleMatcher.matches(.namePattern("ubuntu"), torrent: Torrent(id: 2), trackerHosts: []), "nincs név")
}

await t.test("RuleActions.isEmpty igaz, ha semmit nem állít be") {
    try t.expect(RuleActions().isEmpty, "üres akció")
    var a = RuleActions(); a.seedRatio = 2.0
    try t.expect(!a.isEmpty, "van beállítás")
}

print("\nSzabálymotor — tervezés")

func ruleFixture(_ name: String, _ condition: RuleCondition, _ actions: RuleActions,
                 enabled: Bool = true) -> TorrentRule {
    TorrentRule(name: name, enabled: enabled, condition: condition, actions: actions)
}

await t.test("Az első illeszkedő szabály nyer, a többit nem nézzük") {
    var tor = Torrent(id: 1); tor.hashString = "h1"; tor.name = "A"; tor.labels = []
    let r1 = ruleFixture("első", .trackerHost("x.org"), RuleActions(seedRatio: 2.0))
    let r2 = ruleFixture("második", .trackerHost("x.org"), RuleActions(seedRatio: 9.0))
    let plan = RuleEngine.plan(rules: [r1, r2], torrents: [tor],
                               trackerHosts: [1: ["tracker.x.org"]], alreadyClassified: [])
    try t.expectEqual(plan.count, 1)
    try t.expectEqual(plan[0].ruleName, "első")
    try t.expectEqual(plan[0].effect.seedRatio, 2.0)
}

await t.test("A letiltott szabályt átugorja") {
    var tor = Torrent(id: 1); tor.hashString = "h1"
    let off = ruleFixture("ki", .trackerHost("x.org"), RuleActions(seedRatio: 2.0), enabled: false)
    let on = ruleFixture("be", .trackerHost("x.org"), RuleActions(seedRatio: 3.0))
    let plan = RuleEngine.plan(rules: [off, on], torrents: [tor],
                               trackerHosts: [1: ["x.org"]], alreadyClassified: [])
    let entry = try t.unwrap(plan.first)
    try t.expectEqual(entry.ruleName, "be")
}

await t.test("A már besorolt torrentet kihagyja, force esetén nem") {
    var tor = Torrent(id: 1); tor.hashString = "h1"
    let r = ruleFixture("r", .trackerHost("x.org"), RuleActions(seedRatio: 2.0))
    let skipped = RuleEngine.plan(rules: [r], torrents: [tor],
                                  trackerHosts: [1: ["x.org"]], alreadyClassified: ["h1"])
    try t.expect(skipped.isEmpty, "besorolt -> kihagyva")
    let forced = RuleEngine.plan(rules: [r], torrents: [tor],
                                 trackerHosts: [1: ["x.org"]], alreadyClassified: ["h1"], force: true)
    try t.expectEqual(forced.count, 1)
}

await t.test("A már beállított értéket nem küldi ki újra") {
    var tor = Torrent(id: 1); tor.hashString = "h1"
    tor.seedRatioLimit = 2.0; tor.seedRatioMode = 1
    let r = ruleFixture("r", .trackerHost("x.org"), RuleActions(seedRatio: 2.0))
    let plan = RuleEngine.plan(rules: [r], torrents: [tor],
                               trackerHosts: [1: ["x.org"]], alreadyClassified: [])
    try t.expect(plan.isEmpty, "nincs változás -> a torrent ki sem kerül a tervbe")
}

await t.test("Ugyanaz a limit, de GLOBAL módban, változásnak számít") {
    var tor = Torrent(id: 1); tor.hashString = "h1"
    tor.seedRatioLimit = 2.0; tor.seedRatioMode = 0   // a limit ott van, de a daemon nem használja
    let r = ruleFixture("r", .trackerHost("x.org"), RuleActions(seedRatio: 2.0))
    let plan = RuleEngine.plan(rules: [r], torrents: [tor],
                               trackerHosts: [1: ["x.org"]], alreadyClassified: [])
    try t.expectEqual(plan.count, 1)
}

await t.test("Ugyanaz a limit, de UNLIMITED módban, változásnak számít") {
    var tor = Torrent(id: 1); tor.hashString = "h1"
    tor.seedRatioLimit = 2.0; tor.seedRatioMode = 2   // unlimited — a daemon szintén nem korlátoz
    let r = ruleFixture("r", .trackerHost("x.org"), RuleActions(seedRatio: 2.0))
    let plan = RuleEngine.plan(rules: [r], torrents: [tor],
                               trackerHosts: [1: ["x.org"]], alreadyClassified: [])
    try t.expectEqual(plan.count, 1)
}

await t.test("Ugyanaz az idle limit, de GLOBAL módban, változásnak számít") {
    var tor = Torrent(id: 1); tor.hashString = "h1"
    tor.seedIdleLimit = 30; tor.seedIdleMode = 0
    let r = ruleFixture("r", .trackerHost("x.org"), RuleActions(seedIdleMinutes: 30))
    let plan = RuleEngine.plan(rules: [r], torrents: [tor],
                               trackerHosts: [1: ["x.org"]], alreadyClassified: [])
    try t.expectEqual(plan.count, 1)
}

await t.test("Ugyanaz az idle limit, de UNLIMITED módban, változásnak számít") {
    var tor = Torrent(id: 1); tor.hashString = "h1"
    tor.seedIdleLimit = 30; tor.seedIdleMode = 2
    let r = ruleFixture("r", .trackerHost("x.org"), RuleActions(seedIdleMinutes: 30))
    let plan = RuleEngine.plan(rules: [r], torrents: [tor],
                               trackerHosts: [1: ["x.org"]], alreadyClassified: [])
    try t.expectEqual(plan.count, 1)
}

await t.test("Ugyanaz a feltöltési korlát, de kikapcsolt Limited mellett, változásnak számít") {
    var tor = Torrent(id: 1); tor.hashString = "h1"
    tor.uploadLimit = 100; tor.uploadLimited = false
    let r = ruleFixture("r", .trackerHost("x.org"), RuleActions(uploadLimitKBps: 100))
    let plan = RuleEngine.plan(rules: [r], torrents: [tor],
                               trackerHosts: [1: ["x.org"]], alreadyClassified: [])
    try t.expectEqual(plan.count, 1)
}

await t.test("Ugyanaz a letöltési korlát, de kikapcsolt Limited mellett, változásnak számít") {
    var tor = Torrent(id: 1); tor.hashString = "h1"
    tor.downloadLimit = 200; tor.downloadLimited = false
    let r = ruleFixture("r", .trackerHost("x.org"), RuleActions(downloadLimitKBps: 200))
    let plan = RuleEngine.plan(rules: [r], torrents: [tor],
                               trackerHosts: [1: ["x.org"]], alreadyClassified: [])
    try t.expectEqual(plan.count, 1)
}

await t.test("Csak a ténylegesen változó mező kerül az effect-be, a már helyes mező nem") {
    var tor = Torrent(id: 1); tor.hashString = "h1"
    tor.seedRatioLimit = 2.0; tor.seedRatioMode = 1   // a ratio már helyes és mode=1
    let r = ruleFixture("r", .trackerHost("x.org"),
                        RuleActions(seedRatio: 2.0, seedIdleMinutes: 30))
    let plan = RuleEngine.plan(rules: [r], torrents: [tor],
                               trackerHosts: [1: ["x.org"]], alreadyClassified: [])
    let entry = try t.unwrap(plan.first)
    try t.expect(entry.effect.seedRatio == nil, "a seedRatio nem szerepelhet, mert nem változik")
    try t.expectEqual(entry.changes.count, 1)
    try t.expectEqual(entry.changes[0].field, .seedIdle)
    let args = RuleEngine.arguments(for: entry)
    try t.expect(args.seedRatioLimit == nil, "a torrent-set sem kaphat seedRatioLimit-et")
}

await t.test("needsTorrentSet: stop-only tervnél hamis, korlátnál igaz") {
    var running = Torrent(id: 1); running.hashString = "h1"
    running.status = Torrent.Status.seeding.rawValue
    let stopRule = ruleFixture("r", .trackerHost("x.org"), RuleActions(stop: true))
    let stopPlan = RuleEngine.plan(rules: [stopRule], torrents: [running],
                                   trackerHosts: [1: ["x.org"]], alreadyClassified: [])
    let stopEntry = try t.unwrap(stopPlan.first)
    try t.expect(!stopEntry.needsTorrentSet, "stop-only tervhez nem kell torrent-set")

    var other = Torrent(id: 2); other.hashString = "h2"
    let limitRule = ruleFixture("r", .trackerHost("x.org"), RuleActions(uploadLimitKBps: 100))
    let limitPlan = RuleEngine.plan(rules: [limitRule], torrents: [other],
                                    trackerHosts: [2: ["x.org"]], alreadyClassified: [])
    let limitEntry = try t.unwrap(limitPlan.first)
    try t.expect(limitEntry.needsTorrentSet, "korlát-változáshoz kell torrent-set")
}

await t.test("A seedRatio MINDIG a mode=1 párral megy ki") {
    var tor = Torrent(id: 1); tor.hashString = "h1"
    let r = ruleFixture("r", .trackerHost("x.org"), RuleActions(seedRatio: 2.0, seedIdleMinutes: 30))
    let plan = RuleEngine.plan(rules: [r], torrents: [tor],
                               trackerHosts: [1: ["x.org"]], alreadyClassified: [])
    let args = RuleEngine.arguments(for: try t.unwrap(plan.first))
    try t.expectEqual(args.seedRatioLimit, 2.0)
    try t.expectEqual(args.seedRatioMode, 1)
    try t.expectEqual(args.seedIdleLimit, 30)
    try t.expectEqual(args.seedIdleMode, 1)
}

await t.test("A sebességkorlát a Limited kapcsolóval együtt megy ki") {
    var tor = Torrent(id: 1); tor.hashString = "h1"
    let r = ruleFixture("r", .trackerHost("x.org"),
                        RuleActions(uploadLimitKBps: 100, downloadLimitKBps: 200))
    let plan = RuleEngine.plan(rules: [r], torrents: [tor],
                               trackerHosts: [1: ["x.org"]], alreadyClassified: [])
    let args = RuleEngine.arguments(for: try t.unwrap(plan.first))
    try t.expectEqual(args.uploadLimit, 100)
    try t.expectEqual(args.uploadLimited, true)
    try t.expectEqual(args.downloadLimit, 200)
    try t.expectEqual(args.downloadLimited, true)
}

await t.test("Az addLabels hozzáad, nem helyettesít, és nem duplikál") {
    var tor = Torrent(id: 1); tor.hashString = "h1"; tor.labels = ["meglévő"]
    let r = ruleFixture("r", .trackerHost("x.org"), RuleActions(addLabels: ["új", "meglévő"]))
    let plan = RuleEngine.plan(rules: [r], torrents: [tor],
                               trackerHosts: [1: ["x.org"]], alreadyClassified: [])
    let args = RuleEngine.arguments(for: try t.unwrap(plan.first))
    try t.expectEqual(args.labels, ["meglévő", "új"])
}

await t.test("Ha minden kért címke megvan, nincs változás") {
    var tor = Torrent(id: 1); tor.hashString = "h1"; tor.labels = ["a", "b"]
    let r = ruleFixture("r", .trackerHost("x.org"), RuleActions(addLabels: ["a"]))
    let plan = RuleEngine.plan(rules: [r], torrents: [tor],
                               trackerHosts: [1: ["x.org"]], alreadyClassified: [])
    try t.expect(plan.isEmpty, "nincs új címke -> nincs terv")
}

await t.test("A stop csak futó torrenten számít változásnak") {
    var running = Torrent(id: 1); running.hashString = "h1"
    running.status = Torrent.Status.seeding.rawValue
    var stopped = Torrent(id: 2); stopped.hashString = "h2"
    stopped.status = Torrent.Status.stopped.rawValue
    let r = ruleFixture("r", .trackerHost("x.org"), RuleActions(stop: true))
    let plan = RuleEngine.plan(rules: [r], torrents: [running, stopped],
                               trackerHosts: [1: ["x.org"], 2: ["x.org"]], alreadyClassified: [])
    try t.expectEqual(plan.count, 1)
    try t.expectEqual(plan[0].torrentID, 1)
    try t.expect(plan[0].alsoStop, "a futót le kell állítani")
}

await t.test("A terv mezőnként megmondja a régi és az új értéket") {
    var tor = Torrent(id: 1); tor.hashString = "h1"; tor.name = "A"
    tor.seedRatioLimit = 1.0; tor.seedRatioMode = 1
    let r = ruleFixture("r", .trackerHost("x.org"), RuleActions(seedRatio: 2.0))
    let plan = RuleEngine.plan(rules: [r], torrents: [tor],
                               trackerHosts: [1: ["x.org"]], alreadyClassified: [])
    let entry = try t.unwrap(plan.first)
    let change = try t.unwrap(entry.changes.first { $0.field == .seedRatio })
    try t.expectEqual(change.before, "1.00")
    try t.expectEqual(change.after, "2.00")
}

await t.test("Üres szabálylista vagy üres torrentlista -> üres terv") {
    var tor = Torrent(id: 1); tor.hashString = "h1"
    try t.expect(RuleEngine.plan(rules: [], torrents: [tor], trackerHosts: [:],
                                 alreadyClassified: []).isEmpty, "nincs szabály")
    let r = ruleFixture("r", .trackerHost("x.org"), RuleActions(seedRatio: 2.0))
    try t.expect(RuleEngine.plan(rules: [r], torrents: [], trackerHosts: [:],
                                 alreadyClassified: []).isEmpty, "nincs torrent")
}

await t.test("TorrentRule JSON round-trip minden feltétel-típusra") {
    let actions = RuleActions(seedRatio: 1.5, seedIdleMinutes: 45, uploadLimitKBps: 50,
                              downloadLimitKBps: 75, addLabels: ["a", "b"], stop: true)
    let conditions: [RuleCondition] = [.trackerHost("x.org"), .label("film"), .namePattern("ubuntu")]
    for condition in conditions {
        let rule = ruleFixture("kör", condition, actions)
        let data = try JSONEncoder().encode(rule)
        let decoded = try JSONDecoder().decode(TorrentRule.self, from: data)
        try t.expectEqual(decoded, rule)
    }
}

await t.test("Üres trackerHost/label soha nem illeszkedik") {
    var tor = Torrent(id: 1); tor.labels = ["film"]
    try t.expect(!RuleMatcher.matches(.trackerHost(""), torrent: tor, trackerHosts: ["tracker.x.org"]),
                "üres trackerHost -> false")
    try t.expect(!RuleMatcher.matches(.trackerHost("   "), torrent: tor, trackerHosts: ["tracker.x.org"]),
                "csak whitespace trackerHost -> false")
    try t.expect(!RuleMatcher.matches(.label(""), torrent: tor, trackerHosts: []), "üres label -> false")
    try t.expect(!RuleMatcher.matches(.label("   "), torrent: tor, trackerHosts: []), "csak whitespace label -> false")
}

print("\nTracker-illesztés a daemon mindkét alakján (a JSON → RuleEngine teljes út)")

/// The one line `RuleRunner.plan` uses to turn a decoded torrent into match candidates.
/// Mirrored rather than imported: the app target is out of reach from the Kit tests, and
/// this is precisely the seam every other test sits on one side of — `matchHosts` is
/// tested against raw JSON in isolation, `RuleMatcher` against a hand-written host array
/// that only a 3.x daemon would ever produce. Keep in sync with `RuleRunner.plan`.
func ruleRunnerHosts(_ torrent: Torrent) -> [String] {
    (torrent.trackers ?? []).flatMap(\.matchHosts)
}

/// The same torrent with the same announce URL, as the two daemon generations report it.
let daemonShapes: [(shape: String, json: String)] = [
    ("3.x", #"{"id":1,"hashString":"h1","name":"A","labels":[],"trackers":[{"id":0,"announce":"http://tracker.example.org:6969/announce","tier":0}]}"#),
    ("4.x", #"{"id":1,"hashString":"h1","name":"A","labels":[],"trackers":[{"id":0,"announce":"http://tracker.example.org:6969/announce","sitename":"example","tier":0}]}"#),
]

await t.test("A teljes hoszt — amit a UI mutat — mindkét daemon-alakon tervet ad") {
    for (shape, json) in daemonShapes {
        let tor = try JSONDecoder().decode(Torrent.self, from: Data(json.utf8))
        let rule = ruleFixture("teljes hoszt", .trackerHost("tracker.example.org"),
                               RuleActions(seedRatio: 2.0))
        let plan = RuleEngine.plan(rules: [rule], torrents: [tor],
                                   trackerHosts: [tor.id: ruleRunnerHosts(tor)],
                                   alreadyClassified: [])
        try t.expect(plan.count == 1, "\(shape): a tracker.example.org szabálynak tervet kell adnia")
        try t.expectEqual(plan.first?.ruleName, "teljes hoszt")
    }
}

await t.test("A rövid sitename-alak is mindkét daemon-alakon tervet ad") {
    for (shape, json) in daemonShapes {
        let tor = try JSONDecoder().decode(Torrent.self, from: Data(json.utf8))
        let rule = ruleFixture("sitename", .trackerHost("example"), RuleActions(seedRatio: 2.0))
        let plan = RuleEngine.plan(rules: [rule], torrents: [tor],
                                   trackerHosts: [tor.id: ruleRunnerHosts(tor)],
                                   alreadyClassified: [])
        try t.expect(plan.count == 1, "\(shape): az example szabálynak tervet kell adnia")
    }
}

await t.test("Idegen tracker egyik daemon-alakon sem illeszkedik") {
    for (shape, json) in daemonShapes {
        let tor = try JSONDecoder().decode(Torrent.self, from: Data(json.utf8))
        let rule = ruleFixture("idegen", .trackerHost("other.net"), RuleActions(seedRatio: 2.0))
        let plan = RuleEngine.plan(rules: [rule], torrents: [tor],
                                   trackerHosts: [tor.id: ruleRunnerHosts(tor)],
                                   alreadyClassified: [])
        try t.expect(plan.isEmpty, "\(shape): a permisszívebb jelöltlista nem hozhat téves találatot")
    }
}

print("\nGeoIP / peer sorting")

/// A tiny table in the `Scripts/geoip.py` format: 1.0.0.0–1.255.255.255 AU,
/// 2.0.0.0– unknown, 84.0.0.0– HU; 2001:db8:: – DE (as /64 starts).
func geoFixture() -> Data {
    var raw = Data("TRGEO1".utf8)
    func be<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.bigEndian) { raw.append(contentsOf: $0) } }
    be(UInt16(3)); raw.append(contentsOf: Array("AUHUDE".utf8))
    be(UInt32(3)); be(UInt32(0x0100_0000)); be(UInt32(0x0200_0000)); be(UInt32(0x5400_0000))
    raw.append(contentsOf: [0, 0xFF, 1])
    be(UInt32(2)); be(UInt64(0x2001_0db8_0000_0000)); be(UInt64(0x2001_0db9_0000_0000))
    raw.append(contentsOf: [2, 0xFF])
    return try! (raw as NSData).compressed(using: .zlib) as Data
}

await t.test("GeoIPTable finds IPv4 / IPv6 countries and skips unknown ranges") {
    let geo = try t.unwrap(GeoIPTable(compressed: geoFixture()))
    try t.expectEqual(geo.rangeCount, 5)
    try t.expectEqual(geo.country(for: "1.2.3.4"), "AU")
    try t.expectEqual(geo.country(for: "84.1.2.3"), "HU")
    try t.expectEqual(geo.country(for: "255.255.255.255"), "HU")   // last range runs to the end
    try t.expectEqual(geo.country(for: "2.1.1.1"), nil)            // "ZZ" range
    try t.expectEqual(geo.country(for: "0.0.0.1"), nil)            // before the first start
    try t.expectEqual(geo.country(for: "2001:db8::1"), "DE")
    try t.expectEqual(geo.country(for: "[2001:db8:0:1::5]"), "DE")
    try t.expectEqual(geo.country(for: "2001:db9::1"), nil)
    try t.expectEqual(geo.country(for: "::ffff:84.0.0.1"), "HU")   // IPv4-mapped
    try t.expectEqual(geo.country(for: "not an ip"), nil)
}

await t.test("GeoIPTable rejects data that is not a table") {
    try t.expect(GeoIPTable(compressed: Data("junk".utf8)) == nil, "junk accepted")
    let truncated = try! (Data("TRGEO1".utf8) as NSData).compressed(using: .zlib) as Data
    try t.expect(GeoIPTable(compressed: truncated) == nil, "truncated table accepted")
}

await t.test("Country flag emoji from ISO code") {
    try t.expectEqual(CountryFlag.emoji("HU"), "🇭🇺")
    try t.expectEqual(CountryFlag.emoji("us"), "🇺🇸")
    try t.expectEqual(CountryFlag.emoji("ZZZ"), nil)
    try t.expectEqual(CountryFlag.emoji("1A"), nil)
}

await t.test("Peer addresses sort numerically, IPv4 before IPv6, junk last") {
    let addrs = ["84.20.1.1", "9.1.1.1", "2001:db8::1", "149.112.112.112", "84.3.0.1", "x", "::ffff:172.16.0.1"]
    let sorted = addrs.map { a -> Peer in
        var p = try! JSONDecoder().decode(Peer.self, from: Data(#"{"address":"\#(a)","progress":0,"rateToClient":0,"rateToPeer":0}"#.utf8))
        p.address = a; return p
    }
    let expected = ["9.1.1.1", "84.3.0.1", "84.20.1.1", "149.112.112.112", "::ffff:172.16.0.1", "2001:db8::1", "x"]
    try t.expectEqual(sorted.sorted { $0.addressSortKey < $1.addressSortKey }.map(\.address), expected)
    // The Peers table sorts through KeyPathComparator, which compares *strings* Finder-style
    // (a text key came out in the wrong order) — the dedicated key type must survive it.
    try t.expectEqual(sorted.sorted(using: KeyPathComparator(\Peer.addressSortKey)).map(\.address), expected)
    try t.expectEqual(sorted.sorted(using: KeyPathComparator(\Peer.addressSortKey, order: .reverse)).map(\.address),
                      expected.reversed())
}

// With GEOIP_TABLE=<path to a Scripts/geoip.py output>: sanity checks on the real data.
if let path = ProcessInfo.processInfo.environment["GEOIP_TABLE"] {
    await t.test("Real GeoIP table: loads quickly and knows well-known addresses") {
        let start = Date()
        let geo = try t.unwrap(GeoIPTable(compressed: try Data(contentsOf: URL(fileURLWithPath: path))))
        print("    \(geo.rangeCount) ranges loaded in \(Int(Date().timeIntervalSince(start) * 1000)) ms")
        try t.expectEqual(geo.country(for: "8.8.8.8"), "US")
        try t.expectEqual(geo.country(for: "193.6.1.1"), "HU")        // Hungarian academic network
        try t.expectEqual(geo.country(for: "2001:738::1"), "HU")      // the same, IPv6
        try t.expectEqual(geo.country(for: "172.16.1.1"), nil)        // private
    }
}

await testPathMappings(t)
await testDownloadDirectories(t)
await testTorrentProperties(t)
await testFileTree(t)
await testQueue(t)
await testTrackerEditing(t)
await testWatchFolder(t)
await testHostLocality(t)
await testAppearance(t)
await testJSONRPC(t)
await testLocationReplace(t)

exit(Int32(t.summary()))
