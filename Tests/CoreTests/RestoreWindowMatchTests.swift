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

    func testEditorPlacementRequiresVerifiedDocumentOrWorkspaceIdentity() {
        let missingIdentity = RestoreWindowIdentity(title: "same title", documentPath: nil)
        let other = RestoreWindowIdentity(title: "same title", documentPath: "/outside/file", workspacePath: "/outside")
        let document = RestoreWindowIdentity(title: "changed title", documentPath: "/repo/file")
        let workspace = RestoreWindowIdentity(title: "changed title", documentPath: nil, workspacePath: "/repo")
        XCTAssertNil(RestoreWindowMatch.selectEditor(from: [missingIdentity, other], title: "same title",
                                                      documentPath: "/repo/file", workspacePath: nil))
        XCTAssertEqual(RestoreWindowMatch.selectEditor(from: [other, document], title: "same title",
                                                        documentPath: "/repo/file", workspacePath: nil), 1)
        XCTAssertNil(RestoreWindowMatch.selectEditor(from: [other], title: "same title",
                                                      documentPath: nil, workspacePath: "/repo"))
        XCTAssertEqual(RestoreWindowMatch.selectEditor(from: [other, workspace], title: "same title",
                                                        documentPath: nil, workspacePath: "/repo"), 1)
    }

    func testIncompleteWindowEnumerationCannotProveEditorOrTerminalIdentity() {
        let window = RestoreWindowIdentity(title: "fixture", documentPath: "/repo/file")
        for editor in [false, true] {
            XCTAssertNil(RestoreWindowMatch.selectForPlacement(from: [window], title: "fixture",
                                                               documentPath: "/repo/file", workspacePath: nil,
                                                               editor: editor, complete: false))
            XCTAssertEqual(RestoreWindowMatch.selectForPlacement(from: [window], title: "fixture",
                                                                 documentPath: "/repo/file", workspacePath: nil,
                                                                 editor: editor, complete: true), 0)
        }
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
