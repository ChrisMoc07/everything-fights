import XCTest
import EverythingFightsKit
@testable import EverythingFights

@MainActor
final class AccountTests: XCTestCase {
    func testNamePickerChecksTheNameBeforeAsking() async {
        let model = AppModel(directory: tempDir())
        let none = await model.finishAppleSignIn(name: "chris_m")
        XCTAssertEqual(none, "Start again.", "nothing pending")
        model.pendingApple = PendingAppleSignIn(identityToken: "a.b.c", nonce: "n0nce-123", suggestion: "chris_m")
        let bad = await model.finishAppleSignIn(name: "no spaces allowed")
        XCTAssertEqual(bad, "3-64 letters, numbers, _ or -.")
        XCTAssertNotNil(model.pendingApple, "still waiting for a good name")
        let invalid = await model.nameAvailable("x")
        XCTAssertEqual(invalid, false)
    }

    func testAppleNonceHashIsHexSHA256() {
        XCTAssertEqual(AppleSignIn.sha256("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
}

final class PushTests: XCTestCase {
    func testNotificationsOpenTheRightScreen() {
        XCTAssertEqual(PushHub.link(for: ["kind": "offer", "offerId": 3]), .offers)
        XCTAssertEqual(PushHub.link(for: ["kind": "offer_accepted"]), .offers)
        XCTAssertEqual(PushHub.link(for: ["kind": "defended"]), .inbox)
        XCTAssertEqual(PushHub.link(for: [:]), .inbox)
        XCTAssertEqual(deviceTokenHex(Data([0x0a, 0xff, 0x00])), "0aff00")
    }
}
