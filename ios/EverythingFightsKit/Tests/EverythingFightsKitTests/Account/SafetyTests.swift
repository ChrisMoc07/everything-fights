import Foundation
import XCTest
@testable import EverythingFightsKit

final class SafetyTests: XCTestCase {
    func testBlockReportAndEmptyAnswers() async throws {
        let s = CannedServer()
        s.respond("PUT", "/v1/blocks/bad%20guy", status: 204, body: "")
        s.respond("GET", "/v1/blocks", status: 200, body: #"{"blocked":["bad guy"]}"#)
        s.respond("POST", "/v1/reports", status: 201, body: #"{"id":7}"#)
        let api = APIClient(transport: s, token: "t")
        try await api.block("bad guy")
        let list = try await api.blocked()
        XCTAssertEqual(list, ["bad guy"])
        let id = try await api.report("bad guy", reason: .scam, detail: "fake", offerId: 3)
        XCTAssertEqual(id, 7)
        let body = try XCTUnwrap(s.requests.last?.body)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["reason"] as? String, "scam")
        XCTAssertEqual(json["offerId"] as? Int, 3)
    }

    func testEveryReasonHasWordsAndCommonErrorsAreFriendly() {
        XCTAssertTrue(ReportReason.allCases.allSatisfy { !$0.label.isEmpty })
        XCTAssertNotNil(friendlyError("NOTE_NOT_ALLOWED"))
        XCTAssertNotNil(friendlyError("RATE_LIMITED"))
        XCTAssertNil(friendlyError("SOMETHING_NEW"))
    }
}
