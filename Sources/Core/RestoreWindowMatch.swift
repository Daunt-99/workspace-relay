import Foundation

public struct RestoreWindowIdentity {
    public let title: String
    public let documentPath: String?

    public init(title: String, documentPath: String?) {
        self.title = title
        self.documentPath = documentPath
    }
}

public enum RestoreWindowMatch {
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

    private static func normalized(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
    }
}
