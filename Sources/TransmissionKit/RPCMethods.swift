import Foundation

// MARK: - Field lists

public enum TorrentFields {
    /// Fields sufficient for the list view.
    public static let list: [String] = [
        "id", "name", "hashString", "status", "error", "errorString",
        "isFinished", "isStalled", "recheckProgress", "queuePosition",
        "totalSize", "sizeWhenDone", "leftUntilDone", "percentDone",
        "uploadedEver", "downloadedEver", "uploadRatio",
        "rateDownload", "rateUpload", "eta",
        "peersConnected", "peersSendingToUs", "peersGettingFromUs",
        "addedDate", "doneDate", "activityDate", "downloadDir", "labels",
    ]

    /// Additional fields needed for the detail view.
    public static let detail: [String] = list + [
        "comment", "creator",
        "files", "fileStats", "peers", "trackers", "trackerStats", "priorities", "wanted",
        "downloadLimit", "downloadLimited", "uploadLimit", "uploadLimited",
    ]

    /// Tracker data for the sidebar's tracker filter and the Tracker / Seeds / Leechers
    /// columns. Kept OUT of `list` on purpose: the 5-second poll must not carry every
    /// torrent's announce URLs and tracker stats — the model fetches this only for new
    /// torrents and refreshes it rarely (trackers only re-scrape swarm counts every ~30 min).
    public static let trackers: [String] = ["id", "trackers", "trackerStats"]

    /// The minimal field set the rule engine needs: the values it matches on, plus
    /// every value it might change (so it can skip fields that already match).
    public static let ruleInputs: [String] = [
        "id", "hashString", "name", "status", "labels", "trackers",
        "seedRatioLimit", "seedRatioMode", "seedIdleLimit", "seedIdleMode",
        "uploadLimit", "uploadLimited", "downloadLimit", "downloadLimited",
    ]
}

// MARK: - Argument / response structs

private struct TorrentGetArgs: Encodable {
    let fields: [String]
    let ids: RPCIds?

    private enum CodingKeys: String, CodingKey { case fields, ids, format }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(fields, forKey: .fields)
        try container.encode("objects", forKey: .format)
        if let ids { try container.encode(ids, forKey: .ids) }
    }
}

private struct TorrentGetResult<Item: Decodable>: Decodable {
    let torrents: [Item]
}

private struct IDsArgs: Encodable {
    let ids: RPCIds?
    private enum CodingKeys: String, CodingKey { case ids }
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let ids { try container.encode(ids, forKey: .ids) }
    }
}

private struct RemoveArgs: Encodable {
    let ids: RPCIds?
    let deleteLocalData: Bool
    private enum CodingKeys: String, CodingKey {
        case ids
        case deleteLocalData = "delete-local-data"
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let ids { try container.encode(ids, forKey: .ids) }
        try container.encode(deleteLocalData, forKey: .deleteLocalData)
    }
}

private struct SetLocationArgs: Encodable {
    let ids: RPCIds?
    let location: String
    /// `true` moves the files on disk; `false` only tells the daemon where they already are.
    let move: Bool
    private enum CodingKeys: String, CodingKey { case ids, location, move }
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let ids { try container.encode(ids, forKey: .ids) }
        try container.encode(location, forKey: .location)
        try container.encode(move, forKey: .move)
    }
}

private struct RenamePathArgs: Encodable {
    let ids: RPCIds
    /// The path being renamed, relative to the torrent (the torrent name itself for a top-level rename).
    let path: String
    let name: String
}

private struct TorrentAddArgs: Encodable {
    var filename: String?
    var metainfo: String?
    var paused: Bool?
    var downloadDir: String?
    var labels: [String]?

    private enum CodingKeys: String, CodingKey {
        case filename, metainfo, paused, labels
        case downloadDir = "download-dir"
    }
}

public struct TorrentAddResult: Decodable, Sendable {
    public struct Added: Decodable, Sendable {
        public var id: Int?
        public var name: String?
        public var hashString: String?
    }
    public var added: Added?
    public var duplicate: Added?

    private enum CodingKeys: String, CodingKey {
        case added = "torrent-added"
        case duplicate = "torrent-duplicate"
    }

    public var isDuplicate: Bool { duplicate != nil }
}

/// `torrent-set` arguments (for file-selection / priority editing).
public struct TorrentSetArgs: Encodable, Sendable {
    public var ids: RPCIds
    public var filesWanted: [Int]?
    public var filesUnwanted: [Int]?
    public var priorityHigh: [Int]?
    public var priorityNormal: [Int]?
    public var priorityLow: [Int]?
    public var downloadLimit: Int?
    public var downloadLimited: Bool?
    public var uploadLimit: Int?
    public var uploadLimited: Bool?
    /// Sequential ("streaming") download — Transmission 4.1+. Uses snake_case
    /// (4.1 switched RPC strings to snake_case); only sent when explicitly set.
    public var sequentialDownload: Bool?
    /// User-defined labels (categories/tags) for the torrent.
    public var labels: [String]?
    /// Torrent-level seeding ratio. The daemon only honours it when
    /// `seedRatioMode == 1`; sending the limit alone is silently ineffective.
    public var seedRatioLimit: Double?
    public var seedRatioMode: Int?
    /// Minutes of seeding inactivity, with the same mode rule as the ratio pair.
    public var seedIdleLimit: Int?
    public var seedIdleMode: Int?
    /// Whether the session-wide speed limits also apply to the torrent.
    public var honorsSessionLimits: Bool?
    /// -1 low, 0 normal, 1 high.
    public var bandwidthPriority: Int?
    /// Maximum connected peers for the torrent.
    public var peerLimit: Int?
    public var trackerList: String?
    public var trackerAdd: [String]?
    public var trackerRemove: [Int]?

    public init(ids: RPCIds) {
        self.ids = ids
    }

    private enum CodingKeys: String, CodingKey {
        case ids
        case filesWanted = "files-wanted"
        case filesUnwanted = "files-unwanted"
        case priorityHigh = "priority-high"
        case priorityNormal = "priority-normal"
        case priorityLow = "priority-low"
        case downloadLimit = "downloadLimit"
        case downloadLimited = "downloadLimited"
        case uploadLimit = "uploadLimit"
        case uploadLimited = "uploadLimited"
        case sequentialDownload = "sequential_download"
        case labels
        case seedRatioLimit, seedRatioMode, seedIdleLimit, seedIdleMode
        case honorsSessionLimits, bandwidthPriority
        case peerLimit = "peer-limit"
        case trackerList, trackerAdd, trackerRemove
    }
}

/// `session-set` arguments. All `Optional`: Swift's synthesized `Encodable` encodes optional
/// fields with `encodeIfPresent`, so only the settings actually set are sent.
/// (Read-only fields — version, rpc-version, blocklist-size — are not included.)
public struct SessionSetArgs: Encodable, Sendable {
    // Speed limits
    public var speedLimitDown: Int?
    public var speedLimitDownEnabled: Bool?
    public var speedLimitUp: Int?
    public var speedLimitUpEnabled: Bool?
    // Alternative speed + scheduler
    public var altSpeedDown: Int?
    public var altSpeedUp: Int?
    public var altSpeedEnabled: Bool?
    public var altSpeedTimeEnabled: Bool?
    public var altSpeedTimeBegin: Int?
    public var altSpeedTimeEnd: Int?
    public var altSpeedTimeDay: Int?
    // Peers / clients
    public var peerLimitGlobal: Int?
    public var peerLimitPerTorrent: Int?
    public var peerPort: Int?
    public var peerPortRandomOnStart: Bool?
    public var portForwardingEnabled: Bool?
    public var pexEnabled: Bool?
    public var dhtEnabled: Bool?
    public var lpdEnabled: Bool?
    public var utpEnabled: Bool?
    public var encryption: String?
    // Queues
    public var downloadQueueEnabled: Bool?
    public var downloadQueueSize: Int?
    public var seedQueueEnabled: Bool?
    public var seedQueueSize: Int?
    public var queueStalledEnabled: Bool?
    public var queueStalledMinutes: Int?
    // Download
    public var downloadDir: String?
    public var incompleteDir: String?
    public var incompleteDirEnabled: Bool?
    public var renamePartialFiles: Bool?
    public var startAddedTorrents: Bool?
    // Seeding
    public var seedRatioLimit: Double?
    public var seedRatioLimited: Bool?
    public var idleSeedingLimit: Int?
    public var idleSeedingLimitEnabled: Bool?
    // Blocklist
    public var blocklistEnabled: Bool?
    public var blocklistUrl: String?

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case speedLimitDown = "speed-limit-down"
        case speedLimitDownEnabled = "speed-limit-down-enabled"
        case speedLimitUp = "speed-limit-up"
        case speedLimitUpEnabled = "speed-limit-up-enabled"
        case altSpeedDown = "alt-speed-down"
        case altSpeedUp = "alt-speed-up"
        case altSpeedEnabled = "alt-speed-enabled"
        case altSpeedTimeEnabled = "alt-speed-time-enabled"
        case altSpeedTimeBegin = "alt-speed-time-begin"
        case altSpeedTimeEnd = "alt-speed-time-end"
        case altSpeedTimeDay = "alt-speed-time-day"
        case peerLimitGlobal = "peer-limit-global"
        case peerLimitPerTorrent = "peer-limit-per-torrent"
        case peerPort = "peer-port"
        case peerPortRandomOnStart = "peer-port-random-on-start"
        case portForwardingEnabled = "port-forwarding-enabled"
        case pexEnabled = "pex-enabled"
        case dhtEnabled = "dht-enabled"
        case lpdEnabled = "lpd-enabled"
        case utpEnabled = "utp-enabled"
        case encryption
        case downloadQueueEnabled = "download-queue-enabled"
        case downloadQueueSize = "download-queue-size"
        case seedQueueEnabled = "seed-queue-enabled"
        case seedQueueSize = "seed-queue-size"
        case queueStalledEnabled = "queue-stalled-enabled"
        case queueStalledMinutes = "queue-stalled-minutes"
        case downloadDir = "download-dir"
        case incompleteDir = "incomplete-dir"
        case incompleteDirEnabled = "incomplete-dir-enabled"
        case renamePartialFiles = "rename-partial-files"
        case startAddedTorrents = "start-added-torrents"
        case seedRatioLimit
        case seedRatioLimited
        case idleSeedingLimit = "idle-seeding-limit"
        case idleSeedingLimitEnabled = "idle-seeding-limit-enabled"
        case blocklistEnabled = "blocklist-enabled"
        case blocklistUrl = "blocklist-url"
    }
}

/// `free-space` argument and response.
private struct FreeSpaceArgs: Encodable {
    let path: String
}

struct FreeSpaceResult: Decodable {
    let path: String?
    let sizeBytes: Int?

    private enum CodingKeys: String, CodingKey {
        case path
        case sizeBytes = "size-bytes"
    }
}

/// `port-test` response: whether the daemon's peer port is reachable from the internet
/// (checked by the Transmission project's port-check service).
struct PortTestResult: Decodable {
    let portIsOpen: Bool?

    private enum CodingKeys: String, CodingKey {
        case portIsOpen = "port-is-open"
    }
}

// MARK: - High-level API

public extension RPCClient {
    /// Fetches torrents with the given fields.
    func torrentGet(
        fields: [String] = TorrentFields.list,
        ids: RPCIds = .all
    ) async throws -> [Torrent] {
        let args = TorrentGetArgs(fields: fields, ids: ids.normalizedForRequest)
        let result: TorrentGetResult<Torrent> = try await send(method: "torrent-get", arguments: args)
        return result.torrents
    }

    /// Fetches the batch property editor's fields for the given torrents.
    func torrentProperties(ids: RPCIds) async throws -> [TorrentProperties] {
        let args = TorrentGetArgs(fields: TorrentProperties.fields, ids: ids.normalizedForRequest)
        let result: TorrentGetResult<TorrentProperties> = try await send(method: "torrent-get", arguments: args)
        return result.torrents
    }

    func torrentStart(ids: RPCIds) async throws {
        let _: EmptyArgs = try await sendAction(method: "torrent-start", ids: ids)
    }

    func torrentStop(ids: RPCIds) async throws {
        let _: EmptyArgs = try await sendAction(method: "torrent-stop", ids: ids)
    }

    func torrentVerify(ids: RPCIds) async throws {
        let _: EmptyArgs = try await sendAction(method: "torrent-verify", ids: ids)
    }

    func torrentReannounce(ids: RPCIds) async throws {
        let _: EmptyArgs = try await sendAction(method: "torrent-reannounce", ids: ids)
    }

    /// One daemon operation for the entire selection; the daemon preserves relative order.
    func queueMove(_ move: QueueMove, ids: RPCIds) async throws {
        // An empty selection must never turn into an operation on every torrent.
        if case .ids(let identifiers) = ids, identifiers.isEmpty { return }
        let _: EmptyArgs = try await sendAction(method: move.rawValue, ids: ids)
    }

    func torrentRemove(ids: RPCIds, deleteLocalData: Bool) async throws {
        let args = RemoveArgs(ids: ids.normalizedForRequest, deleteLocalData: deleteLocalData)
        let _: EmptyArgs = try await send(method: "torrent-remove", arguments: args)
    }

    /// Add a torrent from a magnet link or URL (`filename`).
    @discardableResult
    /// `labels` is only understood by RPC 17+ (see `TorrentLabelSupport.addAcceptsLabels`).
    func torrentAdd(filename: String, paused: Bool = false, downloadDir: String? = nil, labels: [String]? = nil) async throws -> TorrentAddResult {
        let args = TorrentAddArgs(filename: filename, metainfo: nil, paused: paused, downloadDir: downloadDir, labels: labels)
        return try await send(method: "torrent-add", arguments: args)
    }

    /// Add a torrent from the contents of a `.torrent` file (base64 metainfo).
    /// Pass nil for paused to honour the daemon’s start-added-torrents setting.
    @discardableResult
    func torrentAdd(metainfoBase64: String, paused: Bool? = false, downloadDir: String? = nil, labels: [String]? = nil) async throws -> TorrentAddResult {
        let args = TorrentAddArgs(filename: nil, metainfo: metainfoBase64, paused: paused, downloadDir: downloadDir, labels: labels)
        return try await send(method: "torrent-add", arguments: args)
    }

    /// Arbitrary `torrent-set` operation (file selection, priority, limits).
    func torrentSet(_ args: TorrentSetArgs) async throws {
        let _: EmptyArgs = try await send(method: "torrent-set", arguments: args)
    }

    /// Moves a torrent's data to `location` (`move: true`), or just records that the data
    /// already lives there (`move: false`).
    ///
    /// Only explicit identifiers are accepted: an omitted `ids` key means *every torrent*
    /// to the daemon, and silently relocating a whole library is not something a caller
    /// should be able to ask for by accident.
    func torrentSetLocation(ids: RPCIds, location: String, move: Bool) async throws {
        guard case .ids(let identifiers) = ids, !identifiers.isEmpty else {
            throw RPCError.rpcFailure("torrent-set-location requires explicit torrent ids")
        }
        let args = SetLocationArgs(ids: .ids(identifiers), location: location, move: move)
        let _: EmptyArgs = try await send(method: "torrent-set-location", arguments: args)
    }

    /// Renames a path inside a single torrent. Passing the torrent's own name as `path`
    /// renames the torrent itself. The RPC spec allows exactly one torrent per call.
    func torrentRenamePath(id: Int, path: String, name: String) async throws {
        let args = RenamePathArgs(ids: .ids([.id(id)]), path: path, name: name)
        let _: EmptyArgs = try await send(method: "torrent-rename-path", arguments: args)
    }

    func sessionGet() async throws -> SessionInfo {
        let info: SessionInfo = try await send(method: "session-get", arguments: EmptyArgs())
        noteDaemonVersion(semver: info.rpcVersionSemver, rpcVersion: info.rpcVersion)
        return info
    }

    /// Modify global settings. Only non-nil fields are sent.
    func sessionSet(_ args: SessionSetArgs) async throws {
        let _: EmptyArgs = try await send(method: "session-set", arguments: args)
    }

    /// Free disk space in bytes at the given (daemon-side) path.
    func freeSpace(path: String) async throws -> Int {
        let result: FreeSpaceResult = try await send(method: "free-space", arguments: FreeSpaceArgs(path: path))
        return result.sizeBytes ?? 0
    }

    /// Asks the daemon to test whether its incoming peer port is open.
    func portTest() async throws -> Bool {
        let result: PortTestResult = try await send(method: "port-test", arguments: EmptyArgs())
        return result.portIsOpen ?? false
    }

    func sessionStats() async throws -> SessionStats {
        try await send(method: "session-stats", arguments: EmptyArgs())
    }

    private func sendAction<Response: Decodable>(method: String, ids: RPCIds) async throws -> Response {
        let args = IDsArgs(ids: ids.normalizedForRequest)
        return try await send(method: method, arguments: args)
    }
}

private extension RPCIds {
    /// For `.all` we do not send an `ids` key (applies to all torrents).
    var normalizedForRequest: RPCIds? {
        if case .all = self { return nil }
        return self
    }
}
