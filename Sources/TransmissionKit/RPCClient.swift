import Foundation

/// Low-level client for the Transmission RPC: the classic protocol, and JSON-RPC 2.0
/// for Transmission 4.1+ (see `RPCProtocol` and `JSONRPC`).
///
/// Handles the `409 → X-Transmission-Session-Id` handshake: if the daemon responds
/// with 409, we store the session id from the header and resend the request once.
///
/// With `RPCProtocol.automatic` it starts on the classic protocol (every daemon speaks it)
/// and switches to JSON-RPC 2.0 once the daemon reports RPC semver 6+ — through the 409's
/// `X-Transmission-Rpc-Version` header or `session-get`. It never switches back.
public actor RPCClient {
    public let config: ServerConfig
    private let session: URLSession
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    /// The current session id received from the daemon (from the 409 handshake).
    private var sessionID: String?

    /// Whether requests currently go out as JSON-RPC 2.0.
    public private(set) var usesJSONRPC: Bool
    private var nextRequestID = 1

    private static let sessionHeader = "X-Transmission-Session-Id"
    private static let rpcVersionHeader = "X-Transmission-Rpc-Version"

    public init(config: ServerConfig, session: URLSession = .shared) {
        self.config = config
        self.session = session
        self.usesJSONRPC = config.rpcProtocol == .jsonRPC
    }

    /// Records what the daemon said about its RPC version; with `.automatic` a 4.1+
    /// daemon moves the client to JSON-RPC 2.0.
    func noteDaemonVersion(semver: String?, rpcVersion: Int?) {
        guard (config.rpcProtocol ?? .automatic) == .automatic, !usesJSONRPC else { return }
        if JSONRPCSupport.isSupported(semver: semver, rpcVersion: rpcVersion) {
            usesJSONRPC = true
        }
    }

    /// Generic RPC call. `Response` is the type of the response's `arguments` field.
    func send<Args: Encodable, Response: Decodable>(
        method: String,
        arguments: Args,
        tag: Int = 0,
        includeIDsKey: Bool = true
    ) async throws -> Response {
        let envelope = RPCRequest(method: method, arguments: arguments, tag: tag)
        let legacyBody = try encoder.encode(envelope)
        return try await perform(legacyBody: legacyBody, allowRetry: true)
    }

    private func perform<Response: Decodable>(
        legacyBody: Data,
        allowRetry: Bool
    ) async throws -> Response {
        guard let url = config.url else { throw RPCError.invalidURL }

        // Captured per request: the protocol may switch while this one is in flight, and
        // the response must be read in the protocol it was asked in.
        let jsonRPC = usesJSONRPC
        let body: Data
        if jsonRPC {
            body = try JSONRPC.requestBody(fromLegacy: legacyBody, id: nextRequestID)
            nextRequestID += 1
        } else {
            body = legacyBody
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let sessionID {
            request.setValue(sessionID, forHTTPHeaderField: Self.sessionHeader)
        }
        if let auth = config.basicAuthHeader {
            request.setValue(auth, forHTTPHeaderField: "Authorization")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            // A cancelled task is not a network failure: callers stop quietly instead of
            // showing "cancelled" as a connection error.
            throw CancellationError()
        } catch {
            throw RPCError.transport(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw RPCError.transport("Nem HTTP válasz érkezett.")
        }

        if let semver = http.value(forHTTPHeaderField: Self.rpcVersionHeader) {
            noteDaemonVersion(semver: semver, rpcVersion: nil)
        }

        switch http.statusCode {
        case 200:
            if jsonRPC, let response = try JSONRPC.decodeResponse(data, as: Response.self, decoder: decoder) {
                return response
            }
            return try decodeResponse(data)
        case 409:
            // Session id handshake: record the new id and retry once. The retry is rebuilt,
            // because the 409's version header may just have switched the protocol.
            guard allowRetry,
                  let newID = http.value(forHTTPHeaderField: Self.sessionHeader) else {
                throw RPCError.missingSessionID
            }
            sessionID = newID
            return try await perform(legacyBody: legacyBody, allowRetry: false)
        case 401, 403:
            throw RPCError.unauthorized
        default:
            throw RPCError.http(http.statusCode)
        }
    }

    private func decodeResponse<Response: Decodable>(_ data: Data) throws -> Response {
        let envelope: RPCResponse<Response>
        do {
            envelope = try decoder.decode(RPCResponse<Response>.self, from: data)
        } catch {
            throw RPCError.decoding(error.localizedDescription)
        }
        guard envelope.result == "success" else {
            throw RPCError.rpcFailure(envelope.result)
        }
        guard let arguments = envelope.arguments else {
            throw RPCError.decoding("Hiányzó 'arguments' a válaszban.")
        }
        return arguments
    }
}
