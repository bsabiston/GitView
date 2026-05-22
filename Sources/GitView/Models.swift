import Foundation

struct RepositoryFile: Identifiable, Hashable {
    let path: String
    let searchPath: String

    init(path: String) {
        self.path = path
        self.searchPath = path.lowercased()
    }

    var id: String { path }
    var name: String { path.split(separator: "/").last.map(String.init) ?? path }
    var parent: String {
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count > 1 else { return "" }
        return parts.dropLast().joined(separator: "/")
    }
}

struct FileCommit: Identifiable, Hashable {
    let hash: String
    let shortHash: String
    let date: Date?
    let rawDate: String
    let author: String
    let message: String
    let pathAtCommit: String
    let diffPaths: [String]
    let deletedAtCommit: Bool

    var id: String { hash + pathAtCommit }
}

enum VersionMode: String, CaseIterable, Identifiable {
    case fullFile = "Full File"
    case diff = "Diff"

    var id: String { rawValue }
}

struct VersionDocument {
    let text: String
    let highlights: [LineHighlight?]
}

enum LineHighlight: Equatable {
    case addition
    case deletion
    case hunk
    case metadata
    case changed
}
