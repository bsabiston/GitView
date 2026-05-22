import Foundation

enum GitServiceError: LocalizedError {
    case repositoryNotFound
    case gitFailed(String)
    case fileMissingAtCommit(String)

    var errorDescription: String? {
        switch self {
        case .repositoryNotFound:
            return "That folder does not appear to be a Git repository."
        case .gitFailed(let message):
            return message.isEmpty ? "Git command failed." : message
        case .fileMissingAtCommit(let path):
            return "The file does not exist at this commit: \(path)"
        }
    }
}

struct GitService {
    func isRepository(_ url: URL) async -> Bool {
        do {
            let result = try await runGit(["rev-parse", "--is-inside-work-tree"], in: url)
            return result.trimmingCharacters(in: .whitespacesAndNewlines) == "true"
        } catch {
            return false
        }
    }

    func listFiles(in repoURL: URL) async throws -> [RepositoryFile] {
        let output = try await runGit(["ls-files", "-z"], in: repoURL)
        return output
            .split(separator: "\u{0}", omittingEmptySubsequences: true)
            .map { RepositoryFile(path: String($0)) }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    func commitsTouchingFile(_ filePath: String, in repoURL: URL) async throws -> [FileCommit] {
        let format = "\u{1e}%H\u{1f}%h\u{1f}%aI\u{1f}%an\u{1f}%s"
        let output = try await runGit([
            "log",
            "--follow",
            "--date=iso-strict",
            "--format=\(format)",
            "--name-status",
            "--",
            filePath
        ], in: repoURL)

        return parseCommitLog(output, selectedPath: filePath)
    }

    func fileContents(at commit: FileCommit, in repoURL: URL) async throws -> VersionDocument {
        guard !commit.deletedAtCommit else {
            throw GitServiceError.fileMissingAtCommit(commit.pathAtCommit)
        }

        let text = try await runGit(["show", "\(commit.hash):\(commit.pathAtCommit)"], in: repoURL)
        let diff = try await unifiedDiff(for: commit, in: repoURL)
        return inlineFullFileDiff(fileText: text, diffText: diff)
    }

    func diff(for commit: FileCommit, in repoURL: URL) async throws -> VersionDocument {
        let output = try await runGit([
            "show",
            "--format=",
            "--find-renames",
            "--find-copies",
            commit.hash,
            "--"
        ] + commit.diffPaths, in: repoURL)

        return VersionDocument(text: output, highlights: diffHighlights(for: output))
    }

    func writeTemporaryVersion(for commit: FileCommit, repoURL: URL) async throws -> URL {
        let text = try await runGit(["show", "\(commit.hash):\(commit.pathAtCommit)"], in: repoURL)
        let repoName = repoURL.lastPathComponent.isEmpty ? "Repository" : repoURL.lastPathComponent
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("GitViewVersions", isDirectory: true)
            .appendingPathComponent(safeFileName(repoName), isDirectory: true)

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let sourceName = URL(fileURLWithPath: commit.pathAtCommit).lastPathComponent
        let fileName = "\(commit.shortHash)-\(safeFileName(sourceName))"
        let url = directory.appendingPathComponent(fileName)
        try text.data(using: .utf8)?.write(to: url, options: .atomic)
        return url
    }

    private func unifiedDiff(for commit: FileCommit, in repoURL: URL) async throws -> String {
        do {
            return try await runGit([
                "diff",
                "--unified=0",
                "\(commit.hash)^",
                commit.hash,
                "--"
            ] + commit.diffPaths, in: repoURL)
        } catch {
            return try await runGit([
                "show",
                "--format=",
                "--unified=0",
                commit.hash,
                "--"
            ] + commit.diffPaths, in: repoURL)
        }
    }

    private func parseCommitLog(_ output: String, selectedPath: String) -> [FileCommit] {
        let records = output
            .split(separator: "\u{1e}", omittingEmptySubsequences: true)
            .map(String.init)

        var currentPath = selectedPath
        var commits: [FileCommit] = []
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fallbackFormatter = ISO8601DateFormatter()
        fallbackFormatter.formatOptions = [.withInternetDateTime]

        for record in records {
            var lines = record.components(separatedBy: .newlines)
            guard !lines.isEmpty else { continue }

            let fields = lines.removeFirst().components(separatedBy: "\u{1f}")
            guard fields.count >= 5 else { continue }

            var pathAtCommit = currentPath
            var diffPaths = [currentPath]
            var deletedAtCommit = false

            for line in lines where !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let parts = line.components(separatedBy: "\t")
                guard let status = parts.first else { continue }

                if status.hasPrefix("R"), parts.count >= 3 {
                    let oldPath = parts[1]
                    let newPath = parts[2]
                    if currentPath == newPath {
                        pathAtCommit = newPath
                        diffPaths = [oldPath, newPath]
                        currentPath = oldPath
                    }
                } else if status.hasPrefix("D"), parts.count >= 2 {
                    pathAtCommit = parts[1]
                    diffPaths = [parts[1]]
                    deletedAtCommit = true
                } else if parts.count >= 2 {
                    pathAtCommit = parts[1]
                    diffPaths = [parts[1]]
                }
            }

            let rawDate = fields[2]
            let date = formatter.date(from: rawDate) ?? fallbackFormatter.date(from: rawDate)
            commits.append(FileCommit(
                hash: fields[0],
                shortHash: fields[1],
                date: date,
                rawDate: rawDate,
                author: fields[3],
                message: fields[4],
                pathAtCommit: pathAtCommit,
                diffPaths: diffPaths,
                deletedAtCommit: deletedAtCommit
            ))
        }

        return commits
    }

    private func inlineFullFileDiff(fileText: String, diffText: String) -> VersionDocument {
        let sourceLines = fileText.components(separatedBy: "\n")
        let hunks = parseDiffHunks(from: diffText)
        guard !hunks.isEmpty else {
            return VersionDocument(text: fileText, highlights: Array(repeating: nil, count: sourceLines.count))
        }

        var renderedLines: [String] = []
        var highlights: [LineHighlight?] = []
        var nextSourceIndex = 0

        for hunk in hunks {
            let insertionIndex = hunk.newCount == 0 ? hunk.newStart : hunk.newStart - 1
            let clampedInsertionIndex = min(max(0, insertionIndex), sourceLines.count)

            while nextSourceIndex < clampedInsertionIndex {
                renderedLines.append("  \(sourceLines[nextSourceIndex])")
                highlights.append(nil)
                nextSourceIndex += 1
            }

            for diffLine in hunk.lines {
                guard !diffLine.hasPrefix("\\") else { continue }

                if diffLine.hasPrefix("-") {
                    renderedLines.append("- \(String(diffLine.dropFirst()))")
                    highlights.append(.deletion)
                } else if diffLine.hasPrefix("+") {
                    renderedLines.append("+ \(String(diffLine.dropFirst()))")
                    highlights.append(.addition)
                    if nextSourceIndex < sourceLines.count {
                        nextSourceIndex += 1
                    }
                } else if diffLine.hasPrefix(" ") {
                    renderedLines.append("  \(String(diffLine.dropFirst()))")
                    highlights.append(nil)
                    if nextSourceIndex < sourceLines.count {
                        nextSourceIndex += 1
                    }
                }
            }
        }

        while nextSourceIndex < sourceLines.count {
            renderedLines.append("  \(sourceLines[nextSourceIndex])")
            highlights.append(nil)
            nextSourceIndex += 1
        }

        return VersionDocument(text: renderedLines.joined(separator: "\n"), highlights: highlights)
    }

    private func parseDiffHunks(from diff: String) -> [DiffHunk] {
        var hunks: [DiffHunk] = []
        var currentHunk: DiffHunk?

        for line in diff.components(separatedBy: "\n") {
            if line.hasPrefix("@@") {
                if let currentHunk {
                    hunks.append(currentHunk)
                }
                currentHunk = parseHunkHeader(line)
                continue
            }

            guard currentHunk != nil,
                  !line.hasPrefix("diff --git"),
                  !line.hasPrefix("index "),
                  !line.hasPrefix("---"),
                  !line.hasPrefix("+++")
            else {
                continue
            }

            currentHunk?.lines.append(line)
        }

        if let currentHunk {
            hunks.append(currentHunk)
        }

        return hunks
    }

    private func parseHunkHeader(_ header: String) -> DiffHunk? {
        let parts = header.split(separator: " ")
        guard parts.count >= 3 else { return nil }

        let oldRange = parseDiffRange(String(parts[1]))
        let newRange = parseDiffRange(String(parts[2]))
        guard let oldRange, let newRange else { return nil }

        return DiffHunk(
            oldStart: oldRange.start,
            oldCount: oldRange.count,
            newStart: newRange.start,
            newCount: newRange.count,
            lines: []
        )
    }

    private func parseDiffRange(_ value: String) -> (start: Int, count: Int)? {
        let trimmed = value.dropFirst()
        let pieces = trimmed.split(separator: ",", maxSplits: 1).map(String.init)
        guard let start = Int(pieces[0]) else { return nil }
        let count = pieces.count > 1 ? Int(pieces[1]) ?? 1 : 1
        return (start, count)
    }

    private func diffHighlights(for text: String) -> [LineHighlight?] {
        text.components(separatedBy: "\n").map { line in
            if line.hasPrefix("+"), !line.hasPrefix("+++") {
                return .addition
            }
            if line.hasPrefix("-"), !line.hasPrefix("---") {
                return .deletion
            }
            if line.hasPrefix("@@") {
                return .hunk
            }
            if line.hasPrefix("diff --git") || line.hasPrefix("index ") || line.hasPrefix("+++") || line.hasPrefix("---") || line.hasPrefix("rename ") || line.hasPrefix("similarity ") {
                return .metadata
            }
            return .metadata
        }
    }

    private func runGit(_ arguments: [String], in repoURL: URL) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["git"] + arguments
            process.currentDirectoryURL = repoURL

            let outputPipe = Pipe()
            let errorPipe = Pipe()
            process.standardOutput = outputPipe
            process.standardError = errorPipe

            try process.run()

            async let outputData = outputPipe.fileHandleForReading.readToEnd()
            async let errorData = errorPipe.fileHandleForReading.readToEnd()

            process.waitUntilExit()

            let output = try await outputData ?? Data()
            let error = try await errorData ?? Data()

            if process.terminationStatus != 0 {
                let message = String(data: error, encoding: .utf8) ?? ""
                throw GitServiceError.gitFailed(message.trimmingCharacters(in: .whitespacesAndNewlines))
            }

            return String(data: output, encoding: .utf8) ?? ""
        }.value
    }

    private func safeFileName(_ value: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        return value
            .components(separatedBy: invalid)
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct DiffHunk {
    let oldStart: Int
    let oldCount: Int
    let newStart: Int
    let newCount: Int
    var lines: [String]
}
