import Foundation
import TransmissionKit

func testLocationReplace(_ t: TestHarness) async {
    print("\nBulk download location replace")

    func torrent(_ id: Int, _ dir: String?) -> Torrent {
        var torrent = Torrent(id: id); torrent.name = "T\(id)"; torrent.downloadDir = dir
        return torrent
    }

    await t.test("Literal replace changes only matching torrents and keeps the rest of the path") {
        let torrents = [torrent(1, "/Volumes/Ext1/Movies"), torrent(2, "/Volumes/Ext1/TV/Show"),
                        torrent(3, "/mnt/nas/Music")]
        guard case .success(let changes) = LocationReplace.plan(
            torrents: torrents, find: "/Volumes/Ext1", replace: "/mnt/nas", regex: false) else {
            throw TestFailure(message: "plan failed")
        }
        try t.expectEqual(changes.map(\.torrentID), [1, 2])
        try t.expectEqual(changes.map(\.newLocation), ["/mnt/nas/Movies", "/mnt/nas/TV/Show"])
        try t.expectEqual(changes[0].oldLocation, "/Volumes/Ext1/Movies")
    }

    await t.test("Literal search is case-sensitive and skips unknown directories") {
        let torrents = [torrent(1, "/data/Movies"), torrent(2, nil), torrent(3, "")]
        guard case .success(let changes) = LocationReplace.plan(
            torrents: torrents, find: "movies", replace: "films", regex: false) else {
            throw TestFailure(message: "plan failed")
        }
        try t.expect(changes.isEmpty, "no case-insensitive match, no unknown directory")
    }

    await t.test("Regex replace supports capture groups") {
        let torrents = [torrent(1, "/Volumes/Disk2/Movies"), torrent(2, "/Volumes/Disk7/TV")]
        guard case .success(let changes) = LocationReplace.plan(
            torrents: torrents, find: "^/Volumes/Disk(\\d+)/", replace: "/mnt/nas/disk$1/", regex: true) else {
            throw TestFailure(message: "plan failed")
        }
        try t.expectEqual(changes.map(\.newLocation), ["/mnt/nas/disk2/Movies", "/mnt/nas/disk7/TV"])
    }

    await t.test("Invalid input is reported instead of producing a plan") {
        let torrents = [torrent(1, "/data/a")]
        try t.expect(LocationReplace.plan(torrents: torrents, find: "", replace: "x", regex: false)
                     == .failure(.emptySearch), "empty search")
        try t.expect(LocationReplace.plan(torrents: torrents, find: "([", replace: "x", regex: true)
                     == .failure(.invalidPattern), "broken regex")
        try t.expect(LocationReplace.plan(torrents: torrents, find: "/data", replace: "data", regex: false)
                     == .failure(.invalidResult(name: "T1", location: "data/a")), "relative result")
        try t.expect(LocationReplace.plan(torrents: torrents, find: "/data/a", replace: "", regex: false)
                     == .failure(.invalidResult(name: "T1", location: "")), "empty result")
    }

    await t.test("A replace that trims to the old path is not a change") {
        let torrents = [torrent(1, "/data/a")]
        guard case .success(let changes) = LocationReplace.plan(
            torrents: torrents, find: "/data/a", replace: "/data/a ", regex: false) else {
            throw TestFailure(message: "plan failed")
        }
        try t.expect(changes.isEmpty, "trailing space only")
    }

    await t.test("Torrents ending up in the same directory share one call, in plan order") {
        let torrents = [torrent(1, "/old/x"), torrent(2, "/old/y"), torrent(3, "/old/x"), torrent(4, "/old/z")]
        guard case .success(let changes) = LocationReplace.plan(
            torrents: torrents, find: "/old", replace: "/new", regex: false) else {
            throw TestFailure(message: "plan failed")
        }
        let groups = LocationReplace.groups(changes)
        try t.expectEqual(groups, [
            LocationReplace.Group(location: "/new/x", torrentIDs: [1, 3]),
            LocationReplace.Group(location: "/new/y", torrentIDs: [2]),
            LocationReplace.Group(location: "/new/z", torrentIDs: [4]),
        ])
    }

    await t.test("Replace location is offered when at least one target has a directory") {
        try t.expect(TorrentRowMenu.isEnabled(.replaceLocation, for: [torrent(1, "/a"), torrent(2, nil)]),
                     "one known directory is enough")
        try t.expect(!TorrentRowMenu.isEnabled(.replaceLocation, for: [torrent(1, nil)]),
                     "no directory, nothing to replace")
    }
}
