import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Wire models (match server/src/http/app.ts)

public struct LoginResponse: Codable, Sendable, Equatable {
    public let token: String
    public let expiresAt: String
    public let playerId: String
}

public struct CoinBalance: Codable, Sendable, Equatable {
    public let owned: Int
    public let reserved: Int
    public let available: Int
}

public struct Holding: Codable, Sendable, Equatable {
    public let market: String
    public let owned: Int
    public let reserved: Int
    public let available: Int
}

public struct OrderInfo: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let market: String
    public let side: String
    public let price: Int
    public let quantity: Int
    public let remaining: Int
    public let state: String
    public let seq: Int
}

public struct Me: Codable, Sendable, Equatable {
    public let playerId: String
    public let coins: CoinBalance
    public let holdings: [Holding]
    public let openOrders: [OrderInfo]
}

public struct OrderResult: Codable, Sendable, Equatable {
    public let seq: Int
    public let orderId: String?
    public let orderState: String?
    public let filledQty: Int?
    public let remainingQty: Int?
    public let tradeIds: [String]?
    public let releasedQty: Int?
}

public struct PriceLevel: Codable, Sendable, Equatable {
    public let price: Int
    public let quantity: Int
    public let orders: Int
}

public struct PublicTrade: Codable, Sendable, Equatable {
    public let id: String
    public let seq: Int
    public let price: Int
    public let quantity: Int
}

public struct MarketSnapshot: Codable, Sendable, Equatable {
    public let market: String
    public let bids: [PriceLevel]
    public let asks: [PriceLevel]
    public let recentTrades: [PublicTrade]

    public var bestBid: Int? { bids.first?.price }
    public var bestAsk: Int? { asks.first?.price }
}

public struct ClaimResult: Codable, Sendable, Equatable {
    public let seq: Int
    public let market: String
    public let claimsLeftToday: Int
}

public enum Side: String, Codable, Sendable { case buy, sell }

// MARK: - Errors

public enum APIError: Error, Equatable, Sendable {
    /// The server answered and said no (bad input, not enough coins, ...). Retrying won't help.
    case rejected(status: Int, code: String)
    /// No answer, or a server failure. The request may or may not have been applied; retry with the same key.
    case unreachable(String)
    case unauthorized
    case decoding(String)

    public var isRetryable: Bool {
        if case .unreachable = self { return true }
        return false
    }
}

// MARK: - Transport

public struct HTTPRequest: Sendable, Equatable {
    public var method: String
    public var path: String
    public var headers: [String: String]
    public var body: Data?
}

public struct HTTPResponse: Sendable {
    public let status: Int
    public let headers: [String: String]
    public let body: Data
}

public protocol HTTPTransport: Sendable {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
}

public struct URLSessionTransport: HTTPTransport {
    public let baseURL: URL
    public let session: URLSession

    public init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    public func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        guard let url = URL(string: request.path, relativeTo: baseURL) else { throw APIError.unreachable("bad url") }
        var r = URLRequest(url: url, timeoutInterval: 15)
        r.httpMethod = request.method
        r.httpBody = request.body
        for (k, v) in request.headers { r.setValue(v, forHTTPHeaderField: k) }
        let (data, response) = try await session.data(for: r)
        guard let http = response as? HTTPURLResponse else { throw APIError.unreachable("no http response") }
        var headers: [String: String] = [:]
        for (k, v) in http.allHeaderFields { headers[String(describing: k).lowercased()] = String(describing: v) }
        return HTTPResponse(status: http.statusCode, headers: headers, body: data)
    }
}

// MARK: - Client

/// Typed client for the exchange API. Every write carries an idempotency key chosen by the caller,
/// so a request whose response was lost can be sent again without doing anything twice.
public struct APIClient: Sendable {
    public let transport: HTTPTransport
    public var token: String?

    public init(transport: HTTPTransport, token: String? = nil) {
        self.transport = transport
        self.token = token
    }

    public struct Replayable<T: Sendable>: Sendable {
        public let value: T
        /// True when the server returned a stored result for an earlier identical request.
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
            do {
                let v = try JSONDecoder().decode(T.self, from: response.body)
                return Replayable(value: v, replayed: response.headers["idempotent-replayed"] == "true")
            } catch {
                throw APIError.decoding(String(describing: error))
            }
        case 401:
            throw APIError.unauthorized
        case 400...499:
            let code = (try? JSONDecoder().decode([String: String].self, from: response.body))?["error"] ?? "HTTP_\(response.status)"
            throw APIError.rejected(status: response.status, code: code)
        default:
            throw APIError.unreachable("HTTP \(response.status)")
        }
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

    /// Turns a scan into a tradable unit. The claim id is the idempotency key, so a retried claim
    /// can never issue twice.
    public func claimScan(fighterType: String, claimId: String) async throws -> Replayable<ClaimResult> {
        try await call("POST", "/v1/claims/scan", body: ["fighterType": fighterType, "claimId": claimId], key: claimId,
                       decoding: ClaimResult.self)
    }
}
