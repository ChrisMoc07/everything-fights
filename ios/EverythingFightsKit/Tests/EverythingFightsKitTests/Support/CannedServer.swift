import Foundation
@testable import EverythingFightsKit

/// Answers each method + path with whatever you set. Records what was sent.
final class CannedServer: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [String: HTTPResponse] = [:]
    private(set) var requests: [HTTPRequest] = []

    func respond(_ method: String, _ path: String, status: Int, body: String) {
        lock.lock(); defer { lock.unlock() }
        answers["\(method) \(path)"] = HTTPResponse(status: status, headers: [:], body: Data(body.utf8))
    }

    func send(_ r: HTTPRequest) async throws -> HTTPResponse { answer(r) }

    private func answer(_ r: HTTPRequest) -> HTTPResponse {
        lock.lock(); defer { lock.unlock() }
        requests.append(r)
        return answers["\(r.method) \(r.path)"] ?? HTTPResponse(status: 404, headers: [:], body: Data(#"{"error":"NOT_FOUND"}"#.utf8))
    }
}
