import Foundation

/// Search and replace inside torrents' download directories ("bulk set-location").
///
/// Kept UI-independent so the preview the sheet shows and the calls it sends are the same,
/// unit-tested computation.
public enum LocationReplace {

    public struct Change: Equatable, Sendable {
        public let torrentID: Int
        public let name: String
        public let oldLocation: String
        public let newLocation: String
    }

    /// One `torrent-set-location` call: every torrent that ends up in the same directory.
    public struct Group: Equatable, Sendable {
        public let location: String
        public let torrentIDs: [Int]

        public init(location: String, torrentIDs: [Int]) {
            self.location = location
            self.torrentIDs = torrentIDs
        }
    }

    public enum PlanError: Error, Equatable {
        case emptySearch
        case invalidPattern
        /// A result would not be an absolute path; the daemon would resolve it surprisingly.
        case invalidResult(name: String, location: String)
    }

    /// The torrents whose directory changes, with old and new location.
    ///
    /// The literal search replaces every occurrence and is case-sensitive, as paths are on most
    /// daemons. With `regex`, `replace` is an NSRegularExpression template (`$1`, …).
    /// Torrents without a known directory, or whose directory does not change, are left out.
    public static func plan(torrents: [Torrent], find: String, replace: String,
                            regex: Bool) -> Result<[Change], PlanError> {
        guard !find.isEmpty else { return .failure(.emptySearch) }
        let expression: NSRegularExpression?
        if regex {
            guard let compiled = try? NSRegularExpression(pattern: find) else { return .failure(.invalidPattern) }
            expression = compiled
        } else {
            expression = nil
        }

        var changes: [Change] = []
        for torrent in torrents {
            guard let old = torrent.downloadDir, !old.isEmpty else { continue }
            let replaced: String
            if let expression {
                let range = NSRange(old.startIndex..., in: old)
                replaced = expression.stringByReplacingMatches(in: old, range: range, withTemplate: replace)
            } else {
                replaced = old.replacingOccurrences(of: find, with: replace)
            }
            guard replaced != old else { continue }
            guard let location = TorrentRowMenu.sanitizedLocation(replaced) else {
                return .failure(.invalidResult(name: torrent.displayName, location: replaced))
            }
            guard location != old else { continue }
            changes.append(Change(torrentID: torrent.id, name: torrent.displayName,
                                  oldLocation: old, newLocation: location))
        }
        return .success(changes)
    }

    /// Torrents moving to the same directory share one call; groups keep the plan's order.
    public static func groups(_ changes: [Change]) -> [Group] {
        var order: [String] = []
        var ids: [String: [Int]] = [:]
        for change in changes {
            if ids[change.newLocation] == nil { order.append(change.newLocation) }
            ids[change.newLocation, default: []].append(change.torrentID)
        }
        return order.map { Group(location: $0, torrentIDs: ids[$0] ?? []) }
    }
}
