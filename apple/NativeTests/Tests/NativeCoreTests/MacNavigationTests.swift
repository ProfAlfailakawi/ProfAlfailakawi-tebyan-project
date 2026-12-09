import XCTest
@testable import TebyanMac

/// Where the Mac app's web view may go: the main frame is تبيان and nothing else; hosts are matched exactly.
final class MacNavigationTests: XCTestCase {
    private let site = URL(string: "https://tebyan.dr-alfailakawi.com")!
    private func main(_ s: String) -> MacNavigation.Decision { MacNavigation.decide(url: URL(string: s), isMainFrame: true, site: site) }
    private func frame(_ s: String) -> MacNavigation.Decision { MacNavigation.decide(url: URL(string: s), isMainFrame: false, site: site) }

    func testTheSiteAndItsFirebaseNamesStayInside() {
        XCTAssertEqual(main("https://tebyan.dr-alfailakawi.com/qawl/q1?tab=ask#x"), .allow)
        XCTAssertEqual(main("https://TEBYAN.dr-alfailakawi.com/"), .allow)
    }

    func testFirebaseAliasesGoToTheCanonicalHostInsideTheApp() {
        XCTAssertEqual(main("https://tebyan-app-2026.firebaseapp.com/__/auth/action?mode=resetPassword&oobCode=x#y"),
                       .redirect(URL(string: "https://tebyan.dr-alfailakawi.com/__/auth/action?mode=resetPassword&oobCode=x#y")!))
        XCTAssertEqual(main("https://TEBYAN-APP-2026.web.app/"), .redirect(URL(string: "https://tebyan.dr-alfailakawi.com/")!))
        XCTAssertEqual(main("https://u:p@tebyan-app-2026.web.app:8443/qawl"), .redirect(URL(string: "https://tebyan.dr-alfailakawi.com/qawl")!))
        XCTAssertNil(MacNavigation.canonical(URL(string: "https://tebyan.dr-alfailakawi.com/")!, site: site))
        XCTAssertNil(MacNavigation.canonical(URL(string: "https://tebyan-clean-2026.web.app/")!, site: site))
        XCTAssertEqual(frame("https://tebyan-app-2026.firebaseapp.com/__/auth/iframe"), .allow, "embedded frames are left alone")
    }

    func testEverythingElseOnTheMainFrameLeavesForTheBrowser() {
        XCTAssertEqual(main("https://example.com/"), .external)
        XCTAssertEqual(main("http://tebyan.dr-alfailakawi.com/"), .external, "plain http is never shown inside")
        XCTAssertEqual(main("mailto:someone@example.com"), .external)
        XCTAssertEqual(main("tel:+96500000000"), .external)
    }

    func testNoBlanketGoogleAndNoLookAlikes() {
        XCTAssertEqual(main("https://storage.googleapis.com/some-bucket/page.html"), .external)
        XCTAssertEqual(main("https://googleapis.com/"), .external)
        XCTAssertEqual(main("https://accounts.google.com/o/oauth2/v2/auth"), .external, "Google refuses an embedded web view anyway")
        XCTAssertEqual(main("https://evil.tebyan.dr-alfailakawi.com/"), .external)
        XCTAssertEqual(main("https://tebyan.dr-alfailakawi.com.evil.example/"), .external)
        XCTAssertEqual(main("https://tebyan.dr-alfailakawi.com@evil.example/"), .external)
        XCTAssertEqual(main("https://tebyan-clean-2026.web.app/"), .external, "the retired project is not this site")
    }

    func testSchemesThatAreNeverOpened() {
        XCTAssertEqual(main("file:///etc/passwd"), .cancel)
        XCTAssertEqual(main("javascript:alert(1)"), .cancel)
        XCTAssertEqual(main("data:text/html,<h1>x</h1>"), .cancel)
        XCTAssertEqual(main("about:config"), .cancel)
        XCTAssertEqual(main("someapp://open"), .cancel)
        XCTAssertEqual(MacNavigation.decide(url: nil, isMainFrame: true, site: site), .cancel)
    }

    func testBlankAndTheSitesOwnBlobs() {
        XCTAssertEqual(main("about:blank"), .allow)
        XCTAssertEqual(main("blob:https://tebyan.dr-alfailakawi.com/0b1c-22"), .allow)
        XCTAssertEqual(main("blob:https://example.com/0b1c-22"), .cancel)
    }

    func testWhatThePageEmbedsIsLeftAlone() {
        XCTAssertEqual(frame("https://www.google.com/recaptcha/api2/anchor"), .allow)
        XCTAssertEqual(frame("https://tebyan-app-2026.firebaseapp.com/__/auth/iframe"), .allow)
        XCTAssertEqual(frame("about:blank"), .allow)
        XCTAssertEqual(frame("http://example.com/"), .cancel)
        XCTAssertEqual(frame("file:///etc/passwd"), .cancel)
    }

    func testCaptureIsForTheSitesOwnPagesOnly() {
        XCTAssertTrue(MacNavigation.allowsCapture(scheme: "https", host: "tebyan.dr-alfailakawi.com", site: site))
        XCTAssertFalse(MacNavigation.allowsCapture(scheme: "http", host: "tebyan.dr-alfailakawi.com", site: site))
        XCTAssertFalse(MacNavigation.allowsCapture(scheme: "https", host: "tebyan-app-2026.web.app", site: site))
        XCTAssertFalse(MacNavigation.allowsCapture(scheme: "https", host: "example.com", site: site))
    }

    func testDownloadNamesCannotLeaveTheChosenFolder() {
        XCTAssertEqual(MacNavigation.safeFilename("report.pdf"), "report.pdf")
        XCTAssertEqual(MacNavigation.safeFilename("../../.ssh/authorized_keys"), "authorized_keys")
        XCTAssertEqual(MacNavigation.safeFilename("..\\..\\x.txt"), "x.txt")
        XCTAssertEqual(MacNavigation.safeFilename(".hidden"), "hidden")
        XCTAssertEqual(MacNavigation.safeFilename("  "), "tebyan-download")
        XCTAssertEqual(MacNavigation.safeFilename("تقرير: قول فصل.pdf"), "تقرير- قول فصل.pdf")
    }
}
