import Foundation

public struct RestoreWindowIdentity {
    public let title: String
    public let documentPath: String?
    public let workspacePath: String?

    public init(title: String, documentPath: String?, workspacePath: String? = nil) {
        self.title = title
        self.documentPath = documentPath
        self.workspacePath = workspacePath
    }
}

public enum RestoreWindowMatch {
    /// Missing or failed candidate reads can make a duplicate appear unique.
    public static func selectForPlacement(
        from candidates: [RestoreWindowIdentity], title: String?, documentPath: String?,
        workspacePath: String?, editor: Bool, complete: Bool
    ) -> Int? {
        guard complete else { return nil }
        if editor {
            return selectEditor(from: candidates, title: title, documentPath: documentPath, workspacePath: workspacePath)
        }
        return select(from: candidates, title: title, documentPath: nil, allowSingleFallback: false)
    }

    public static func select(
        from candidates: [RestoreWindowIdentity], title: String?, documentPath: String?,
        allowSingleFallback: Bool
    ) -> Int? {
        let expectedDocument = documentPath.map(normalized)
        let candidateDocuments = candidates.map { $0.documentPath.map(normalized) }

        if let expectedDocument {
            let matches = candidates.indices.filter { candidateDocuments[$0] == expectedDocument }
            if matches.count == 1 { return matches.first }
            if !matches.isEmpty {
                // An exact document match is stronger than a title on another window.
                guard let title, !title.isEmpty else { return nil }
                let withTitle = matches.filter { candidates[$0].title == title }
                return withTitle.count == 1 ? withTitle.first : nil
            }
        }
        if let title, !title.isEmpty {
            let matchingTitles = candidates.indices.filter {
                candidates[$0].title == title && (expectedDocument == nil || candidateDocuments[$0] == nil)
            }
            if matchingTitles.count == 1 { return matchingTitles.first }
        }
        guard allowSingleFallback, candidates.count == 1,
              expectedDocument == nil || candidateDocuments[0] == nil else { return nil }
        return 0
    }

    /// For an editor, do not position a window unless its identity is verified.
    /// A title can break a tie between verified matches but cannot create one.
    public static func selectEditor(
        from candidates: [RestoreWindowIdentity], title: String?, documentPath: String?, workspacePath: String?
    ) -> Int? {
        func canonical(_ path: String) -> String {
            URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
        }
        let expected = (documentPath ?? workspacePath).map(canonical)
        guard let expected else { return nil }
        let matches = candidates.indices.filter { index in
            let observed = documentPath == nil ? candidates[index].workspacePath : candidates[index].documentPath
            return observed.map(canonical) == expected
        }
        if matches.count == 1 { return matches.first }
        guard let title, !title.isEmpty else { return nil }
        let titled = matches.filter { candidates[$0].title == title }
        return titled.count == 1 ? titled.first : nil
    }

    private static func normalized(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
    }
}
