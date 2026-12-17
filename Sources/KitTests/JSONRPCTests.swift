import Foundation
import TransmissionKit

private func jsonRPCClient(_ rpcProtocol: RPCProtocol? = .jsonRPC) -> RPCClient {
    RPCClient(config: ServerConfig(host: "127.0.0.1", port: 9091, rpcProtocol: rpcProtocol),
              session: MockURLProtocol.makeSession())
}

private func body(_ index: Int) throws -> [String: Any] {
    let data = MockURLProtocol.lastBodies[index]
    guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw RPCError.decoding("not an object")
    }
    return json
}

private func reply(_ json: String) -> (Int, [String: String], Data) { (200, [:], Data(json.utf8)) }

func testJSONRPC(_ t: TestHarness) async {
    print("\nJSON-RPC 2.0")

    await t.test("Version gate: semver 6+ or, without semver, rpc-version 18+") {
        try t.expect(JSONRPCSupport.isSupported(semver: "6.0.0", rpcVersion: 18), "4.1.0")
        try t.expect(JSONRPCSupport.isSupported(semver: "6.1.0", rpcVersion: nil), "later 4.x")
        try t.expect(!JSONRPCSupport.isSupported(semver: "5.3.0", rpcVersion: 17), "4.0.x")
        try t.expect(!JSONRPCSupport.isSupported(semver: "5.3.0", rpcVersion: 99), "semver wins")
        try t.expect(JSONRPCSupport.isSupported(semver: nil, rpcVersion: 18), "no semver")
        try t.expect(!JSONRPCSupport.isSupported(semver: nil, rpcVersion: nil), "unknown")
    }

    await t.test("torrent-get goes out as torrent_get with snake_case params and field names") {
        MockURLProtocol.reset()
        MockURLProtocol.handler = { _, _ in reply(#"{"jsonrpc":"2.0","result":{"torrents":[]},"id":1}"#) }
        _ = try await jsonRPCClient().torrentGet(fields: ["id", "hashString", "peer-limit", "isUTP"], ids: .recentlyActive)
        let json = try body(0)
        try t.expectEqual(json["jsonrpc"] as? String, "2.0")
        try t.expectEqual(json["method"] as? String, "torrent_get")
        try t.expect(json["id"] is Int, "a request id, so it is not a notification")
        try t.expect(json["arguments"] == nil && json["tag"] == nil, "no classic envelope keys")
        let params = try t.unwrap(json["params"] as? [String: Any])
        try t.expectEqual(params["fields"] as? [String], ["id", "hash_string", "peer_limit", "is_utp"])
        try t.expectEqual(params["ids"] as? String, "recently_active")
        try t.expectEqual(params["format"] as? String, "objects")
    }

    await t.test("Request ids increase per request") {
        MockURLProtocol.reset()
        MockURLProtocol.handler = { _, _ in reply(#"{"jsonrpc":"2.0","result":{},"id":1}"#) }
        let client = jsonRPCClient()
        try await client.torrentStart(ids: .ids([.id(1)]))
        try await client.torrentStop(ids: .ids([.id(1)]))
        let first = try t.unwrap(try body(0)["id"] as? Int), second = try t.unwrap(try body(1)["id"] as? Int)
        try t.expect(first < second, "distinct, increasing ids")
        try t.expectEqual(try body(1)["method"] as? String, "torrent_stop")
    }

    await t.test("Keys are snake_cased, values (paths, labels) are not") {
        MockURLProtocol.reset()
        MockURLProtocol.handler = { _, _ in reply(#"{"jsonrpc":"2.0","result":{},"id":1}"#) }
        var args = TorrentSetArgs(ids: .ids([.hash("abc")]))
        args.filesWanted = [0]
        args.downloadLimited = true
        args.labels = ["Movie-HD", "camelCase"]
        args.peerLimit = 40
        args.sequentialDownload = true
        try await jsonRPCClient().torrentSet(args)
        try await jsonRPCClient().torrentRemove(ids: .ids([.id(3)]), deleteLocalData: true)
        try await jsonRPCClient().torrentSetLocation(ids: .ids([.id(3)]), location: "/data/Some-Dir", move: true)
        let set = try t.unwrap(try body(0)["params"] as? [String: Any])
        try t.expectEqual(set["files_wanted"] as? [Int], [0])
        try t.expectEqual(set["download_limited"] as? Bool, true)
        try t.expectEqual(set["peer_limit"] as? Int, 40)
        try t.expectEqual(set["sequential_download"] as? Bool, true)
        try t.expectEqual(set["labels"] as? [String], ["Movie-HD", "camelCase"])
        try t.expectEqual(set["ids"] as? [String], ["abc"])
        let remove = try t.unwrap(try body(1)["params"] as? [String: Any])
        try t.expectEqual(try body(1)["method"] as? String, "torrent_remove")
        try t.expectEqual(remove["delete_local_data"] as? Bool, true)
        let location = try t.unwrap(try body(2)["params"] as? [String: Any])
        try t.expectEqual(try body(2)["method"] as? String, "torrent_set_location")
        try t.expectEqual(location["location"] as? String, "/data/Some-Dir")
    }

    await t.test("snake_case torrent responses decode into the classic models") {
        MockURLProtocol.reset()
        MockURLProtocol.handler = { _, _ in reply(#"""
        {"jsonrpc":"2.0","id":1,"result":{"torrents":[{"id":5,"name":"N","hash_string":"h",
         "percent_done":0.5,"rate_download":10,"peers_sending_to_us":2,"download_dir":"/d",
         "upload_ratio":1.5,"seed_ratio_mode":1,"wanted":[true,false],
         "files":[{"name":"f","length":10,"bytes_completed":5}],
         "file_stats":[{"bytes_completed":5,"wanted":false,"priority":-1}],
         "peers":[{"address":"1.2.3.4","client_name":"qB","flag_str":"D","progress":1,
                   "rate_to_client":3,"rate_to_peer":4,"is_encrypted":true,"is_utp":false}],
         "tracker_stats":[{"announce":"http://t/a","host":"t","seeder_count":7,"leecher_count":1,
                           "last_announce_succeeded":true}]}]}}
        """#) }
        let torrent = try t.unwrap(try await jsonRPCClient().torrentGet(fields: TorrentFields.detail).first)
        try t.expectEqual(torrent.hashString, "h")
        try t.expectEqual(torrent.percentDone, 0.5)
        try t.expectEqual(torrent.rateDownload, 10)
        try t.expectEqual(torrent.peersSendingToUs, 2)
        try t.expectEqual(torrent.downloadDir, "/d")
        try t.expectEqual(torrent.seedRatioMode, 1)
        try t.expectEqual(torrent.wanted, [1, 0])
        try t.expectEqual(torrent.files?.first?.bytesCompleted, 5)
        try t.expectEqual(torrent.fileStats?.first?.wanted, false)
        try t.expectEqual(torrent.peers?.first?.clientName, "qB")
        try t.expectEqual(torrent.peers?.first?.rateToPeer, 4)
        try t.expectEqual(torrent.trackerStats?.first?.seederCount, 7)
        try t.expectEqual(torrent.swarmSeeders, 7)
    }

    await t.test("session_get: kebab-case model keys and the encryption value rename") {
        MockURLProtocol.reset()
        MockURLProtocol.handler = { _, _ in reply(#"""
        {"jsonrpc":"2.0","id":1,"result":{"version":"4.1.0","rpc_version":18,"rpc_version_semver":"6.0.0",
         "download_dir":"/downloads","speed_limit_down":500,"seed_ratio_limit":2.0,"seed_ratio_limited":true,
         "encryption":"allowed","alt_speed_enabled":true}}
        """#) }
        let info = try await jsonRPCClient().sessionGet()
        try t.expectEqual(info.downloadDir, "/downloads")
        try t.expectEqual(info.speedLimitDown, 500)
        try t.expectEqual(info.seedRatioLimit, 2.0)
        try t.expectEqual(info.seedRatioLimited, true)
        try t.expectEqual(info.altSpeedEnabled, true)
        try t.expectEqual(info.rpcVersionSemver, "6.0.0")
        try t.expect(info.encryptionValue == .tolerated, "allowed reads back as tolerated")
        try t.expectEqual(try body(0)["method"] as? String, "session_get")
    }

    await t.test("session_set sends snake_case keys and encryption \"allowed\"") {
        MockURLProtocol.reset()
        MockURLProtocol.handler = { _, _ in reply(#"{"jsonrpc":"2.0","result":{},"id":1}"#) }
        var args = SessionSetArgs()
        args.speedLimitDown = 100
        args.seedRatioLimited = true
        args.encryption = Encryption.tolerated.rawValue
        args.downloadDir = "/x"
        try await jsonRPCClient().sessionSet(args)
        let params = try t.unwrap(try body(0)["params"] as? [String: Any])
        try t.expectEqual(Set(params.keys), Set(["speed_limit_down", "seed_ratio_limited", "encryption", "download_dir"]))
        try t.expectEqual(params["encryption"] as? String, "allowed")
    }

    await t.test("Other responses: torrent_add duplicate, free_space, port_test, session_stats") {
        MockURLProtocol.reset()
        MockURLProtocol.handler = { request, count in
            switch count {
            case 1: return reply(#"{"jsonrpc":"2.0","id":1,"result":{"torrent_duplicate":{"id":2,"name":"D","hash_string":"hh"}}}"#)
            case 2: return reply(#"{"jsonrpc":"2.0","id":2,"result":{"path":"/d","size_bytes":1234,"total_size":9999}}"#)
            case 3: return reply(#"{"jsonrpc":"2.0","id":3,"result":{"port_is_open":true,"ip_protocol":"ipv4"}}"#)
            default: return reply(#"{"jsonrpc":"2.0","id":4,"result":{"active_torrent_count":3,"download_speed":7,"torrent_count":9}}"#)
            }
        }
        let client = jsonRPCClient()
        let added = try await client.torrentAdd(filename: "magnet:?xt=urn:btih:x")
        try t.expect(added.isDuplicate, "duplicate")
        try t.expectEqual(added.duplicate?.hashString, "hh")
        try t.expectEqual(try await client.freeSpace(path: "/d"), 1234)
        try t.expectEqual(try await client.portTest(), true)
        let stats = try await client.sessionStats()
        try t.expectEqual(stats.activeTorrentCount, 3)
        try t.expectEqual(stats.downloadSpeed, 7)
        try t.expectEqual(try body(0)["method"] as? String, "torrent_add")
        try t.expectEqual(try body(2)["method"] as? String, "port_test")
    }

    await t.test("Error responses: error_string first, then message") {
        MockURLProtocol.reset()
        MockURLProtocol.handler = { _, count in
            count == 1
                ? reply(#"{"jsonrpc":"2.0","id":1,"error":{"code":8,"message":"HTTP error from backend service","data":{"error_string":"Couldn't test port: No Response (0)"}}}"#)
                : reply(#"{"jsonrpc":"2.0","id":2,"error":{"code":9,"message":"invalid or corrupt torrent file"}}"#)
        }
        let client = jsonRPCClient()
        do { _ = try await client.portTest(); try t.expect(false, "must throw") }
        catch RPCError.rpcFailure(let message) { try t.expectEqual(message, "Couldn't test port: No Response (0)") }
        do { _ = try await client.torrentAdd(metainfoBase64: "AAAA"); try t.expect(false, "must throw") }
        catch RPCError.rpcFailure(let message) {
            // WatchFolderImporter matches this exact text to mark a file as invalid.
            try t.expectEqual(message, "invalid or corrupt torrent file")
        }
    }

    await t.test("A classic reply to a forced JSON-RPC request is still understood") {
        MockURLProtocol.reset()
        MockURLProtocol.handler = { _, _ in reply(#"{"result":"no method name"}"#) }
        do { _ = try await jsonRPCClient().sessionStats(); try t.expect(false, "must throw") }
        catch RPCError.rpcFailure(let message) { try t.expectEqual(message, "no method name") }
    }

    print("\nJSON-RPC 2.0 — automatic detection")

    let classicSession4_1 = #"{"result":"success","arguments":{"version":"4.1.0","rpc-version":18,"rpc-version-semver":"6.0.0"}}"#
    let classicSession4_0 = #"{"result":"success","arguments":{"version":"4.0.6","rpc-version":17,"rpc-version-semver":"5.3.0"}}"#
    let jsonRPCEmpty = #"{"jsonrpc":"2.0","result":{"torrents":[]},"id":1}"#

    await t.test("Automatic: classic until session-get reports 4.1, then JSON-RPC") {
        MockURLProtocol.reset()
        MockURLProtocol.handler = { _, count in reply(count == 1 ? classicSession4_1 : jsonRPCEmpty) }
        let client = jsonRPCClient(nil)
        try t.expect(!(await client.usesJSONRPC), "starts classic")
        _ = try await client.sessionGet()
        try t.expectEqual(try body(0)["method"] as? String, "session-get")
        try t.expect(await client.usesJSONRPC, "switched")
        _ = try await client.torrentGet()
        try t.expectEqual(try body(1)["method"] as? String, "torrent_get")
    }

    await t.test("Automatic: a 4.0 daemon stays on the classic protocol") {
        MockURLProtocol.reset()
        MockURLProtocol.handler = { _, count in
            reply(count == 1 ? classicSession4_0 : #"{"result":"success","arguments":{"torrents":[]}}"#)
        }
        let client = jsonRPCClient(.automatic)
        _ = try await client.sessionGet()
        _ = try await client.torrentGet()
        try t.expect(!(await client.usesJSONRPC), "classic")
        try t.expectEqual(try body(1)["method"] as? String, "torrent-get")
    }

    await t.test("Automatic: the 409's X-Transmission-Rpc-Version switches the retry") {
        MockURLProtocol.reset()
        MockURLProtocol.handler = { _, count in
            count == 1
                ? (409, ["X-Transmission-Session-Id": "S", "X-Transmission-Rpc-Version": "6.0.0"], Data())
                : reply(jsonRPCEmpty)
        }
        let client = jsonRPCClient(nil)
        _ = try await client.torrentGet()
        try t.expectEqual(try body(0)["method"] as? String, "torrent-get")
        try t.expectEqual(try body(1)["method"] as? String, "torrent_get")
        try t.expectEqual(MockURLProtocol.requestCount, 2)
    }

    await t.test("Classic forced: a 4.1 daemon does not switch the client") {
        MockURLProtocol.reset()
        MockURLProtocol.handler = { _, count in
            count == 1
                ? (409, ["X-Transmission-Session-Id": "S", "X-Transmission-Rpc-Version": "6.0.0"], Data())
                : reply(classicSession4_1)
        }
        let client = jsonRPCClient(.legacy)
        _ = try await client.sessionGet()
        try t.expect(!(await client.usesJSONRPC), "stays classic")
        try t.expectEqual(try body(1)["method"] as? String, "session-get")
    }

    await t.test("ServerConfig without rpcProtocol (older servers.json) decodes as automatic") {
        let old = try JSONEncoder().encode(ServerConfig())
        var json = try t.unwrap(try JSONSerialization.jsonObject(with: old) as? [String: Any])
        json.removeValue(forKey: "rpcProtocol")
        let decoded = try JSONDecoder().decode(ServerConfig.self, from: try JSONSerialization.data(withJSONObject: json))
        try t.expect(decoded.rpcProtocol == nil, "nil = automatic")
        let forced = ServerConfig(rpcProtocol: .jsonRPC)
        let roundTrip = try JSONDecoder().decode(ServerConfig.self, from: try JSONEncoder().encode(forced))
        try t.expect(roundTrip.rpcProtocol == .jsonRPC, "persisted")
        try t.expectEqual(try String(decoding: JSONEncoder().encode(RPCProtocol.jsonRPC), as: UTF8.self), "\"jsonrpc\"")
    }
}
