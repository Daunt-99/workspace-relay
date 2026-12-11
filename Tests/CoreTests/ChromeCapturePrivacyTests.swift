import Foundation
import XCTest
import WorkspaceCore

final class ChromeCapturePrivacyTests: XCTestCase {
    private func check(_ address: String, allowed: Bool, file: StaticString = #filePath, line: UInt = #line) throws {
        let handler = ChromeCapturePrivacy.filterScript(blockedDomains: ["blocked.test", "other.test"])
        let script = try XCTUnwrap(NSAppleScript(source: handler + "\nreturn my allowedTabURL(\"" + address + "\")"))
        var error: NSDictionary?
        let value = script.executeAndReturnError(&error)
        XCTAssertNil(error, String(describing: error), file: file, line: line)
        XCTAssertEqual(value.booleanValue, allowed, file: file, line: line)
    }

    func testRejectsExactBlockedHostAndSubdomain() throws {
        try check("https://blocked.test/path", allowed: false)
        try check("https://private.Blocked.Test.:443/path", allowed: false)
        try check("https://other.test", allowed: false)
    }

    func testAllowsLookalikeHostsAndDeveloperPorts() throws {
        try check("https://unblocked.test/path", allowed: true)
        try check("https://blocked.test.allowed.test/path", allowed: true)
        try check("http://localhost:3000/blocked.test", allowed: true)
        try check("http://[::1]:3000", allowed: true)
    }

    func testRejectsCredentialsNonWebAndUnqualifiedURLs() throws {
        try check("https://user:secret@allowed.test/", allowed: false)
        try check("file:///tmp/allowed.test", allowed: false)
        try check("chrome://settings/", allowed: false)
        try check("/relative", allowed: false)
    }
}
