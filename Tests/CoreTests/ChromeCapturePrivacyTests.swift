import Foundation
import XCTest
import WorkspaceCore

final class ChromeCapturePrivacyTests: XCTestCase {
    private func check(_ address: String, allowed: Bool, file: StaticString = #filePath, line: UInt = #line) throws {
        let handler = ChromeCapturePrivacy.filterScript(blockedDomains: CaptureBlocklist(
            domains: [" *.Blocked.Test. ", "https://other.test:8443/account",
            "localhost:8080", "//portal.test/private", "team.test/login?via=work"]
        ).domains)
        let script = try XCTUnwrap(NSAppleScript(source: handler + "\nreturn my allowedTabURL(\"" + address + "\")"))
        var error: NSDictionary?
        let value = script.executeAndReturnError(&error)
        XCTAssertNil(error, String(describing: error), file: file, line: line)
        XCTAssertEqual(value.booleanValue, allowed, file: file, line: line)
    }

    func testPastedURLAndWildcardApplyToSwiftFiltering() throws {
        let rules = CaptureBlocklist(domains: [" *.Blocked.Test. ", "https://other.test:8443/account",
            "localhost:8080", "//portal.test/private", "team.test/login?via=work"])
        XCTAssertEqual(rules.domains, ["blocked.test", "other.test", "localhost", "portal.test", "team.test"])
        for address in ["https://blocked.test/", "http://sub.other.test:3000/",
                        "http://localhost:9090/", "https://portal.test/", "https://sub.team.test/"] {
            XCTAssertFalse(rules.allows(url: try XCTUnwrap(URL(string: address))))
        }
        XCTAssertTrue(rules.allows(url: try XCTUnwrap(URL(string: "https://unblocked.test/"))))
    }

    func testRejectsExactBlockedHostAndSubdomain() throws {
        try check("https://blocked.test/path", allowed: false)
        try check("https://private.Blocked.Test.:443/path", allowed: false)
        try check("https://other.test", allowed: false)
    }

    func testSchemeLessRulesApplyAcrossPortsAndPaths() throws {
        try check("http://localhost:3000/", allowed: false)
        try check("https://sub.portal.test/public", allowed: false)
        try check("https://team.test/", allowed: false)
        try check("https://otherteam.test/login", allowed: true)
    }

    func testAllowsLookalikeHostsAndDeveloperPorts() throws {
        try check("https://unblocked.test/path", allowed: true)
        try check("https://blocked.test.allowed.test/path", allowed: true)
        try check("http://127.0.0.1:3000/blocked.test", allowed: true)
        try check("http://[::1]:3000", allowed: true)
    }

    func testRejectsCredentialsNonWebAndUnqualifiedURLs() throws {
        try check("https://user:secret@allowed.test/", allowed: false)
        try check("file:///tmp/allowed.test", allowed: false)
        try check("chrome://settings/", allowed: false)
        try check("/relative", allowed: false)
    }
}
