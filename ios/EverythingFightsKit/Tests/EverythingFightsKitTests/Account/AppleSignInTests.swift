import Foundation
import XCTest
@testable import EverythingFightsKit

final class AppleSignInTests: XCTestCase {
    func testNameRulesMatchTheServer() {
        XCTAssertTrue(PlayerName.isValid("chris_m"))
        XCTAssertTrue(PlayerName.isValid("A-b_9"))
        XCTAssertFalse(PlayerName.isValid("ab"))
        XCTAssertFalse(PlayerName.isValid("has space"))
        XCTAssertFalse(PlayerName.isValid("émile"))
        XCTAssertFalse(PlayerName.isValid("SYSTEM_FEES"))
        XCTAssertFalse(PlayerName.isValid(String(repeating: "a", count: 65)))
    }

    func testSuggestionsAreAlwaysValid() {
        for given in ["Chris M.", "", nil, "Zoë", "  Al  ", "x", "Mary-Jane Watson the Third of Many Names"] {
            let s = PlayerName.suggest(from: given)
            XCTAssertTrue(PlayerName.isValid(s), "\(String(describing: given)) -> \(s)")
        }
        XCTAssertEqual(PlayerName.suggest(from: "Chris M."), "chris_m")
    }

    func testNoncesAreRandomAndLongEnough() {
        let a = PlayerName.nonce(), b = PlayerName.nonce()
        XCTAssertEqual(a.count, 32)
        XCTAssertNotEqual(a, b)
    }

    func testFakeServerFlow() async throws {
        let fake = CannedServer()
        fake.respond("POST", "/v1/auth/apple", status: 409, body: #"{"error":"NEEDS_PLAYER_ID"}"#)
        let api = APIClient(transport: fake)
        do {
            _ = try await api.signInWithApple(identityToken: "x.y.z", nonce: "n", playerId: nil)
            XCTFail("needs a name first")
        } catch let e as APIError {
            XCTAssertEqual(e, .rejected(status: 409, code: "NEEDS_PLAYER_ID"))
        }
        fake.respond("POST", "/v1/auth/apple", status: 200,
                     body: #"{"token":"t0123456789012345678901","expiresAt":"2026-11-24T00:00:00.000Z","playerId":"chris_m","created":true}"#)
        let ok = try await api.signInWithApple(identityToken: "x.y.z", nonce: "n", playerId: "chris_m")
        XCTAssertTrue(ok.created)
        let sent = try XCTUnwrap(fake.requests.last?.body)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: sent) as? [String: Any])
        XCTAssertEqual(json["playerId"] as? String, "chris_m")
        XCTAssertEqual(json["nonce"] as? String, "n")
    }
}
