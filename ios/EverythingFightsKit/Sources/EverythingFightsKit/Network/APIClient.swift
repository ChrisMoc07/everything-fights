import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Talks to the server. Every write takes a key you pick, so if an answer gets lost you can
/// just send it again and nothing happens twice.
public struct APIClient: Sendable {
    public let transport: HTTPTransport
    public var token: String?

    public init(transport: HTTPTransport, token: String? = nil) {
        self.transport = transport
        self.token = token
    }

    public struct Replayable<T: Sendable>: Sendable {
        public let value: T
        /// The server had already done this one and sent back the old answer.
        public let replayed: Bool
    }

    func call<T: Decodable & Sendable>(_ method: String, _ path: String, body: [String: Any]? = nil, key: String? = nil,
                                       decoding: T.Type) async throws -> Replayable<T> {
        var headers = ["accept": "application/json"]
        if let token { headers["authorization"] = "Bearer \(token)" }
        if let key { headers["idempotency-key"] = key }
        var data: Data?
        if let body {
            headers["content-type"] = "application/json"
            data = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        }
        let response: HTTPResponse
        do {
            response = try await transport.send(HTTPRequest(method: method, path: path, headers: headers, body: data))
        } catch let e as APIError {
            throw e
        } catch {
            throw APIError.unreachable(String(describing: error))
        }
        switch response.status {
        case 200...299:
            // 204 and friends: nothing to decode
            if response.body.isEmpty, let none = NoContent() as? T {
                return Replayable(value: none, replayed: false)
            }
            do {
                let v = try JSONDecoder().decode(T.self, from: response.body)
                return Replayable(value: v, replayed: response.headers["idempotent-replayed"] == "true")
            } catch {
                throw APIError.decoding(String(describing: error))
            }
        case 401:
            throw APIError.unauthorized
        case 400...499:
            // error bodies can have extra fields; we only care about "error"
            let obj = (try? JSONSerialization.jsonObject(with: response.body)) as? [String: Any]
            let code = obj?["error"] as? String ?? "HTTP_\(response.status)"
            throw APIError.rejected(status: response.status, code: code)
        default:
            throw APIError.unreachable("HTTP \(response.status)")
        }
    }

    /// For calls that answer with no body (204).
    func callNoContent(_ method: String, _ path: String) async throws -> Replayable<NoContent> {
        try await call(method, path, decoding: NoContent.self)
    }

    public func devLogin(playerId: String) async throws -> LoginResponse {
        try await call("POST", "/v1/dev/login", body: ["playerId": playerId], decoding: LoginResponse.self).value
    }

    public func me() async throws -> Me {
        try await call("GET", "/v1/me", decoding: Me.self).value
    }

    public func market(_ market: String) async throws -> MarketSnapshot {
        try await call("GET", "/v1/markets/\(market)", decoding: MarketSnapshot.self).value
    }

    public func placeOrder(market: String, side: Side, price: Int, quantity: Int, key: String) async throws -> Replayable<OrderResult> {
        try await call("POST", "/v1/orders", body: ["market": market, "side": side.rawValue, "price": price, "quantity": quantity],
                       key: key, decoding: OrderResult.self)
    }

    public func cancelOrder(_ id: String, key: String) async throws -> Replayable<OrderResult> {
        try await call("DELETE", "/v1/orders/\(id)", key: key, decoding: OrderResult.self)
    }

    /// Chart buckets the server accepts, in seconds.
    public static let historyBuckets = [300, 900, 3600, 14400, 86400]

    public func history(_ market: String, bucket: Int = 3600, limit: Int = 48) async throws -> PriceHistory {
        try await call("GET", "/v1/markets/\(market)/history?bucket=\(bucket)&limit=\(limit)", decoding: PriceHistory.self).value
    }

    public func markets() async throws -> MarketsOverview {
        try await call("GET", "/v1/markets", decoding: MarketsOverview.self).value
    }

    public func leaderboard(limit: Int = 20) async throws -> Leaderboard {
        try await call("GET", "/v1/leaderboard?limit=\(limit)", decoding: Leaderboard.self).value
    }

    /// Turns a scan into a tradable unit. The claim id is the key, so retries never mint twice.
    public func claimScan(fighterType: String, claimId: String) async throws -> Replayable<ClaimResult> {
        try await call("POST", "/v1/claims/scan", body: ["fighterType": fighterType, "claimId": claimId], key: claimId,
                       decoding: ClaimResult.self)
    }
}
