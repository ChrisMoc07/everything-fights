import Foundation
@testable import EverythingFightsKit

/// An in-memory stand-in for the exchange API with the same idempotency rules:
/// same key + same body = stored answer (with the replay header); same key + different body = 422.
final class FakeServer: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    var log: [HTTPRequest] = []
    var applied: [String: (body: Data?, response: HTTPResponse)] = [:]
    var claimsToday = 0
    var claimLimit = 10
    var offline = false
    /// Apply the next N requests on the "server", then pretend the response was lost.
    var loseResponses = 0
    var holdings: [String: Int] = [:]
    var coins = 500
    var orderSeq = 0

    func send(_ r: HTTPRequest) async throws -> HTTPResponse { try sendLocked(r) }

    private func sendLocked(_ r: HTTPRequest) throws -> HTTPResponse {
        lock.lock(); defer { lock.unlock() }
        log.append(r)
        if offline { throw URLError(.notConnectedToInternet) }
        let resp = handle(r)
        if loseResponses > 0 { loseResponses -= 1; throw URLError(.timedOut) }
        return resp
    }

    private func json(_ status: Int, _ obj: Any, replayed: Bool = false) -> HTTPResponse {
        HTTPResponse(status: status, headers: replayed ? ["idempotent-replayed": "true"] : [:],
                     body: try! JSONSerialization.data(withJSONObject: obj))
    }

    private func handle(_ r: HTTPRequest) -> HTTPResponse {
        if r.headers["authorization"] != "Bearer good-token" { return json(401, ["error": "UNAUTHORIZED"]) }
        if let key = r.headers["idempotency-key"] {
            if let prior = applied[key] {
                if prior.body != r.body { return json(422, ["error": "REQUEST_KEY_REUSED"]) }
                return HTTPResponse(status: prior.response.status, headers: ["idempotent-replayed": "true"], body: prior.response.body)
            }
            let out = apply(r)
            applied[key] = (r.body, out)
            return out
        }
        return apply(r)
    }

    private func apply(_ r: HTTPRequest) -> HTTPResponse {
        let body = r.body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        switch (r.method, r.path) {
        case ("POST", "/v1/claims/scan"):
            guard claimsToday < claimLimit else { return json(429, ["error": "SCAN_LIMIT_REACHED"]) }
            claimsToday += 1
            let m = "\(body["fighterType"]!)_v1"
            holdings[m, default: 0] += 1
            return json(201, ["seq": claimsToday, "market": m, "claimsLeftToday": claimLimit - claimsToday])
        case ("POST", "/v1/orders"):
            let price = body["price"] as! Int, qty = body["quantity"] as! Int
            if body["side"] as! String == "buy" && price * qty > coins { return json(409, ["error": "INSUFFICIENT_COINS"]) }
            orderSeq += 1
            return json(201, ["seq": orderSeq, "orderId": "o\(orderSeq)", "orderState": "open", "filledQty": 0, "remainingQty": qty, "tradeIds": []])
        case ("DELETE", _):
            return json(200, ["seq": 99, "orderId": String(r.path.split(separator: "/").last!), "orderState": "canceled", "releasedQty": 1])
        case ("GET", "/v1/me"):
            return json(200, ["playerId": "alice", "coins": ["owned": coins, "reserved": 0, "available": coins],
                              "holdings": holdings.map { ["market": $0.key, "owned": $0.value, "reserved": 0, "available": $0.value] },
                              "openOrders": []])
        default:
            return json(404, ["error": "NOT_FOUND"])
        }
    }

    func count(_ method: String, _ path: String) -> Int { log.filter { $0.method == method && $0.path == path }.count }
}
