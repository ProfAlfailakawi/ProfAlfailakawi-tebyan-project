import XCTest
@testable import TebyanLogic

/// «حسابٌ واحد» sheet rules (apple/ios/App/App/Screens/Logic/IdentitySheetLogic.swift).
final class IdentitySheetTests: XCTestCase {
    private let challenge = String(repeating: "A", count: 21) + "_-" + String(repeating: "z", count: 20)
    private let done = "https://tebyan.dr-alfailakawi.com/api/auth/identity/app/done"

    func testChallengeShape() {
        XCTAssertEqual(IdentitySheetLogic.validChallenge(from: ["challenge": challenge]), challenge)
        XCTAssertNil(IdentitySheetLogic.validChallenge(from: ["challenge": "short"]))
        XCTAssertNil(IdentitySheetLogic.validChallenge(from: ["challenge": challenge + "x"]))
        XCTAssertNil(IdentitySheetLogic.validChallenge(from: ["challenge": String(repeating: "/", count: 43)]))
        XCTAssertNil(IdentitySheetLogic.validChallenge(from: "not a dict"))
    }

    func testOnlyOurPageInTheMainFrame() {
        XCTAssertTrue(IdentitySheetLogic.isTrustedSender(scheme: "https", host: "tebyan.dr-alfailakawi.com", isMainFrame: true))
        XCTAssertFalse(IdentitySheetLogic.isTrustedSender(scheme: "https", host: "tebyan.dr-alfailakawi.com", isMainFrame: false))
        XCTAssertFalse(IdentitySheetLogic.isTrustedSender(scheme: "http", host: "tebyan.dr-alfailakawi.com", isMainFrame: true))
        XCTAssertFalse(IdentitySheetLogic.isTrustedSender(scheme: "https", host: "evil.example", isMainFrame: true))
    }

    func testStartURL() {
        XCTAssertEqual(IdentitySheetLogic.startURL(challenge: challenge)?.absoluteString,
                       "https://tebyan.dr-alfailakawi.com/api/auth/identity/app/start?challenge=\(challenge)")
        XCTAssertNil(IdentitySheetLogic.startURL(challenge: "bad"))
    }

    func testCallbackIsOurExactHttpsPath() {
        XCTAssertTrue(IdentitySheetLogic.isCallback(URL(string: "\(done)#code=x")))
        XCTAssertFalse(IdentitySheetLogic.isCallback(URL(string: "\(done)/x")))
        XCTAssertFalse(IdentitySheetLogic.isCallback(URL(string: "https://evil.example/api/auth/identity/app/done")))
        XCTAssertFalse(IdentitySheetLogic.isCallback(URL(string: "tebyan://api/auth/identity/app/done")))
    }

    func testOutcomeFromFragment() {
        let code = String(repeating: "c", count: 43)
        XCTAssertEqual(IdentitySheetLogic.outcome(callbackURL: URL(string: "\(done)#code=\(code)"), failed: false, cancelled: false), .code(code))
        XCTAssertEqual(IdentitySheetLogic.outcome(callbackURL: URL(string: "\(done)#error=not-linked&code=\(code)"), failed: false, cancelled: false), .error("not-linked"))
        // A code in the query (would reach logs) is not accepted.
        XCTAssertEqual(IdentitySheetLogic.outcome(callbackURL: URL(string: "\(done)?code=\(code)"), failed: false, cancelled: false), .error("failed"))
        XCTAssertEqual(IdentitySheetLogic.outcome(callbackURL: URL(string: "https://evil.example/api/auth/identity/app/done#code=\(code)"), failed: false, cancelled: false), .error("failed"))
        XCTAssertEqual(IdentitySheetLogic.outcome(callbackURL: URL(string: "\(done)#code=short"), failed: false, cancelled: false), .error("failed"))
        XCTAssertEqual(IdentitySheetLogic.outcome(callbackURL: URL(string: "\(done)#error=%3Cscript%3E"), failed: false, cancelled: false), .error("failed"))
        XCTAssertEqual(IdentitySheetLogic.outcome(callbackURL: nil, failed: true, cancelled: true), .error("cancelled"))
        XCTAssertEqual(IdentitySheetLogic.outcome(callbackURL: nil, failed: true, cancelled: false), .error("failed"))
    }

    func testScriptIsJSONEncoded() {
        let script = IdentitySheetLogic.script(for: .error("not-linked"), challenge: challenge)
        XCTAssertEqual(script, "window.dispatchEvent(new CustomEvent('tebyan-identity',{detail:{\"challenge\":\"\(challenge)\",\"error\":\"not-linked\"}}))")
        XCTAssertTrue(IdentitySheetLogic.script(for: .code("x'\u{2028}"), challenge: "bad").contains("\\u2028"))
        XCTAssertTrue(IdentitySheetLogic.script(for: .code("x"), challenge: "bad").contains("\"challenge\":\"\""))
    }
}
