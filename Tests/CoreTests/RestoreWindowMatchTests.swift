import XCTest
import WorkspaceCore

final class RestoreWindowMatchTests: XCTestCase {
    func testExactDocumentWinsWhenTitlesAreDuplicatedOrChanged() {
        let a = RestoreWindowIdentity(title: "main.swift", documentPath: "/repo/a/main.swift")
        let b = RestoreWindowIdentity(title: "main.swift — Edited", documentPath: "/repo/b/main.swift")
        XCTAssertEqual(RestoreWindowMatch.select(from: [a, b], title: "main.swift",
                                                  documentPath: "/repo/b/./main.swift", allowSingleFallback: false), 1)
    }

    func testMatchingTitleBreaksTieOnlyAmongExactDocuments() {
        let a = RestoreWindowIdentity(title: "old title", documentPath: "/repo/main.swift")
        let b = RestoreWindowIdentity(title: "restored title", documentPath: "/repo/main.swift")
        let c = RestoreWindowIdentity(title: "restored title", documentPath: "/other/main.swift")
        XCTAssertEqual(RestoreWindowMatch.select(from: [a, b, c], title: "restored title",
                                                  documentPath: "/repo/main.swift", allowSingleFallback: true), 1)
        XCTAssertNil(RestoreWindowMatch.select(from: [a, a, c], title: "restored title",
                                               documentPath: "/repo/main.swift", allowSingleFallback: true))
    }

    func testKnownDifferentDocumentIsNeverMovedEvenWhenItIsTheOnlyWindow() {
        let a = RestoreWindowIdentity(title: "main.swift", documentPath: "/other/main.swift")
        XCTAssertNil(RestoreWindowMatch.select(from: [a], title: "main.swift",
                                               documentPath: "/repo/main.swift", allowSingleFallback: true))
    }

    func testMissingAXDocumentRetainsConservativeFallback() {
        let a = RestoreWindowIdentity(title: "new title", documentPath: nil)
        XCTAssertNil(RestoreWindowMatch.select(from: [a, a], title: "new title",
                                               documentPath: "/repo/main.swift", allowSingleFallback: true))
        XCTAssertNil(RestoreWindowMatch.select(from: [a], title: "old title",
                                               documentPath: "/repo/main.swift", allowSingleFallback: false))
        XCTAssertEqual(RestoreWindowMatch.select(from: [a], title: "old title",
                                                  documentPath: "/repo/main.swift", allowSingleFallback: true), 0)
    }
}
