import Foundation

/// Which wire protocol to speak to a daemon.
///
/// Raw values are persisted in `servers.json` — don't rename them.
public enum RPCProtocol: String, Codable, CaseIterable, Sendable {
    /// Classic protocol until the daemon reports Transmission 4.1+ (RPC semver 6+),
    /// then JSON-RPC 2.0.
    case automatic
    /// Always the classic `{"method","arguments","tag"}` protocol (works with 4.1+ too,
    /// which still accepts it as deprecated).
    case legacy
    /// Always JSON-RPC 2.0. Daemons older than 4.1 do not understand it.
    case jsonRPC = "jsonrpc"
}

/// Version gate for JSON-RPC 2.0 (added in Transmission 4.1.0, RPC semver 6.0.0, rpc-version 18).
public enum JSONRPCSupport {
    public static let minimumSemverMajor = 6
    public static let minimumRPCVersion = 18

    /// `semver` is `rpc-version-semver` (or the 409's `X-Transmission-Rpc-Version` header);
    /// the integer `rpc-version` is only consulted when no semver is known.
    public static func isSupported(semver: String?, rpcVersion: Int?) -> Bool {
        if let semver, let major = Int(semver.split(separator: ".").first ?? "") {
            return major >= minimumSemverMajor
        }
        return (rpcVersion ?? 0) >= minimumRPCVersion
    }
}

/// Translation between the app's classic request/response shapes and JSON-RPC 2.0.
///
/// The typed argument and model structs keep their classic key names (camelCase and
/// kebab-case). Requests are encoded classically and their keys rewritten to snake_case;
/// responses get each snake_case key duplicated under its camelCase and kebab-case
/// spelling, so the same `Decodable` models read both protocols. Transmission 4.1's
/// renames are mechanical, apart from a few values handled here explicitly.
enum JSONRPC {
    static let version = "2.0"

    // MARK: Requests

    /// Builds a JSON-RPC 2.0 request from a classic request body (`{"method","arguments","tag"}`).
    static func requestBody(fromLegacy legacyBody: Data, id: Int) throws -> Data {
        guard let legacy = try JSONSerialization.jsonObject(with: legacyBody) as? [String: Any],
              let method = legacy["method"] as? String else {
            throw RPCError.decoding("Invalid request")
        }
        let params = snakeCased(legacy["arguments"] ?? [String: Any](), key: nil)
        let request: [String: Any] = [
            "jsonrpc": version,
            "method": snakeCase(method),
            "params": params,
            "id": id,
        ]
        return try JSONSerialization.data(withJSONObject: request, options: [.withoutEscapingSlashes])
    }

    /// Rewrites keys to snake_case. Values are left alone — user paths, labels and URLs
    /// must survive untouched — except for the few that name protocol vocabulary.
    static func snakeCased(_ value: Any, key: String?) -> Any {
        switch value {
        case let dict as [String: Any]:
            var out: [String: Any] = [:]
            for (k, v) in dict { out[snakeCase(k)] = snakeCased(v, key: k) }
            return out
        case let array as [Any]:
            if key == "fields" { return array.map { ($0 as? String).map(snakeCase) ?? $0 } }
            return array.map { snakeCased($0, key: nil) }
        case let string as String:
            if key == "ids", string == "recently-active" { return "recently_active" }
            if key == "encryption", string == "tolerated" { return "allowed" }
            return string
        default:
            return value
        }
    }

    /// `hashString` → `hash_string`, `delete-local-data` → `delete_local_data`,
    /// `isUTP` → `is_utp`. Already snake_case input is returned unchanged.
    static func snakeCase(_ key: String) -> String {
        let chars = Array(key)
        var out = ""
        for (i, c) in chars.enumerated() {
            if c == "-" { out.append("_"); continue }
            if c.isUppercase {
                let prev: Character? = i > 0 ? chars[i - 1] : nil
                let next: Character? = i + 1 < chars.count ? chars[i + 1] : nil
                let afterLower = prev.map { $0.isLowercase || $0.isNumber } ?? false
                let endsAcronym = (prev?.isUppercase ?? false) && (next?.isLowercase ?? false)
                if afterLower || endsAcronym { out.append("_") }
                out.append(contentsOf: c.lowercased())
            } else {
                out.append(c)
            }
        }
        return out
    }

    // MARK: Responses

    /// Decodes a JSON-RPC 2.0 response into the classic model `Response`.
    ///
    /// Returns nil if `data` is not a JSON-RPC response (no `jsonrpc` member), so the
    /// caller can fall back to classic decoding.
    static func decodeResponse<Response: Decodable>(
        _ data: Data,
        as type: Response.Type,
        decoder: JSONDecoder
    ) throws -> Response? {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw RPCError.decoding(error.localizedDescription)
        }
        guard let envelope = object as? [String: Any], envelope["jsonrpc"] != nil else { return nil }

        if let error = envelope["error"] as? [String: Any] {
            throw RPCError.rpcFailure(failureMessage(error))
        }
        let result = envelope["result"].flatMap { $0 is NSNull ? nil : $0 } ?? [String: Any]()
        guard result is [String: Any] else {
            throw RPCError.decoding("Hiányzó 'result' a válaszban.")
        }
        do {
            let normalized = try JSONSerialization.data(withJSONObject: classicKeyed(result, key: nil))
            return try decoder.decode(Response.self, from: normalized)
        } catch {
            throw RPCError.decoding(error.localizedDescription)
        }
    }

    /// The daemon's own explanation (`data.error_string`) when it sent one, otherwise the
    /// error's generic message — which for bad metainfo is the same text the classic
    /// protocol returned ("invalid or corrupt torrent file", "unrecognized info").
    static func failureMessage(_ error: [String: Any]) -> String {
        if let data = error["data"] as? [String: Any],
           let detail = data["error_string"] as? String, !detail.isEmpty {
            return detail
        }
        if let message = error["message"] as? String, !message.isEmpty { return message }
        return "JSON-RPC error \(error["code"].map { "\($0)" } ?? "?")"
    }

    /// Adds the camelCase and kebab-case spelling of every snake_case key (both, because
    /// the classic protocol used each in different places — `downloadDir` on torrents,
    /// `download-dir` in the session), and maps the few changed values back.
    static func classicKeyed(_ value: Any, key: String?) -> Any {
        switch value {
        case let dict as [String: Any]:
            var out: [String: Any] = [:]
            for (k, v) in dict {
                let converted = classicKeyed(v, key: k)
                out[k] = converted
                guard k.contains("_") else { continue }
                let camel = camelCase(k), kebab = k.replacingOccurrences(of: "_", with: "-")
                if out[camel] == nil, dict[camel] == nil { out[camel] = converted }
                if out[kebab] == nil, dict[kebab] == nil { out[kebab] = converted }
            }
            return out
        case let array as [Any]:
            // `wanted` became a boolean array in 4.1; the classic protocol sent 0/1.
            if key == "wanted" { return array.map { ($0 as? Bool).map { $0 ? 1 : 0 } ?? $0 } }
            return array.map { classicKeyed($0, key: nil) }
        case let string as String:
            if key == "encryption", string == "allowed" { return "tolerated" }
            return string
        default:
            return value
        }
    }

    /// `hash_string` → `hashString`.
    static func camelCase(_ key: String) -> String {
        let parts = key.split(separator: "_", omittingEmptySubsequences: true)
        guard let first = parts.first else { return key }
        return String(first) + parts.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
    }
}
