import AppKit
import Foundation

@MainActor
final class AppViewModel: ObservableObject {
    @Published var repoURL: URL?
    @Published var files: [RepositoryFile] = []
    @Published var filteredFiles: [RepositoryFile] = []
    @Published var filteredFilesRevision = 0
    @Published var searchText = "" {
        didSet {
            scheduleFileFilter()
        }
    }
    @Published var selectedFile: RepositoryFile?
    @Published var commits: [FileCommit] = []
    @Published var selectedCommit: FileCommit?
    @Published var mode: VersionMode = .fullFile
    @Published var document = VersionDocument(text: "Choose a Git repository to begin.", highlights: [])
    @Published var statusText = "No repository selected."
    @Published var isLoadingFiles = false
    @Published var isLoadingCommits = false
    @Published var isLoadingDocument = false
    @Published var errorMessage: String?

    private let git = GitService()
    private let lastRepoKey = "GitView.LastRepositoryPath"
    private var fileFilterTask: Task<Void, Never>?

    var repoDisplayName: String {
        repoURL?.path ?? "No repository selected"
    }

    init() {
        if let path = UserDefaults.standard.string(forKey: lastRepoKey), !path.isEmpty {
            Task {
                await openRepository(URL(fileURLWithPath: path), remember: false)
            }
        }
    }

    func chooseRepository() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Git Repository"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Open"

        if panel.runModal() == .OK, let url = panel.url {
            Task {
                await openRepository(url, remember: true)
            }
        }
    }

    func openRepository(_ url: URL, remember: Bool) async {
        isLoadingFiles = true
        errorMessage = nil
        statusText = "Opening \(url.path)..."

        guard await git.isRepository(url) else {
            isLoadingFiles = false
            repoURL = nil
            files = []
            filteredFiles = []
            filteredFilesRevision += 1
            statusText = "Choose a Git repository."
            errorMessage = GitServiceError.repositoryNotFound.localizedDescription
            return
        }

        do {
            let loadedFiles = try await git.listFiles(in: url)
            repoURL = url
            files = loadedFiles
            filteredFiles = Self.filterFiles(loadedFiles, matching: searchText)
            filteredFilesRevision += 1
            selectedFile = nil
            selectedCommit = nil
            commits = []
            document = VersionDocument(text: "Select a file to see its history.", highlights: [])
            statusText = "\(loadedFiles.count) tracked files loaded."

            if remember {
                UserDefaults.standard.set(url.path, forKey: lastRepoKey)
            }
        } catch {
            errorMessage = error.localizedDescription
            statusText = "Could not load files."
            files = []
            filteredFiles = []
            filteredFilesRevision += 1
        }

        isLoadingFiles = false
    }

    func selectFile(_ file: RepositoryFile?) {
        guard selectedFile != file else { return }
        selectedFile = file
        selectedCommit = nil
        commits = []

        guard let file, let repoURL else {
            document = VersionDocument(text: "Select a file to see its history.", highlights: [])
            return
        }

        Task {
            await loadCommits(for: file, repoURL: repoURL)
        }
    }

    func selectCommit(_ commit: FileCommit?) {
        selectedCommit = commit
        guard let commit, let repoURL else { return }

        Task {
            await loadDocument(for: commit, repoURL: repoURL)
        }
    }

    func refreshDocument() {
        guard let commit = selectedCommit, let repoURL else { return }
        Task {
            await loadDocument(for: commit, repoURL: repoURL)
        }
    }

    func openSelectedVersionExternally() {
        guard let selectedCommit, let repoURL else { return }

        Task {
            do {
                let url = try await git.writeTemporaryVersion(for: selectedCommit, repoURL: repoURL)
                NSWorkspace.shared.open(url)
                statusText = "Opened \(url.lastPathComponent)."
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func loadCommits(for file: RepositoryFile, repoURL: URL) async {
        isLoadingCommits = true
        isLoadingDocument = false
        errorMessage = nil
        document = VersionDocument(text: "Loading history for \(file.path)...", highlights: [])
        statusText = "Loading commits..."

        do {
            let loadedCommits = try await git.commitsTouchingFile(file.path, in: repoURL)
            commits = loadedCommits
            statusText = "\(loadedCommits.count) commits touched \(file.name)."

            if let newest = loadedCommits.first {
                selectedCommit = newest
                await loadDocument(for: newest, repoURL: repoURL)
            } else {
                document = VersionDocument(text: "No commits found for \(file.path).", highlights: [])
            }
        } catch {
            errorMessage = error.localizedDescription
            statusText = "Could not load file history."
            document = VersionDocument(text: error.localizedDescription, highlights: [])
        }

        isLoadingCommits = false
    }

    private func loadDocument(for commit: FileCommit, repoURL: URL) async {
        isLoadingDocument = true
        errorMessage = nil

        do {
            switch mode {
            case .fullFile:
                document = try await git.fileContents(at: commit, in: repoURL)
            case .diff:
                document = try await git.diff(for: commit, in: repoURL)
            }
            statusText = "\(mode.rawValue) loaded for \(commit.shortHash)."
        } catch {
            document = VersionDocument(text: error.localizedDescription, highlights: [.metadata])
            errorMessage = error.localizedDescription
            statusText = "Could not load selected version."
        }

        isLoadingDocument = false
    }

    private func scheduleFileFilter() {
        let query = searchText
        let allFiles = files

        fileFilterTask?.cancel()
        fileFilterTask = Task { [weak self] in
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                try? await Task.sleep(nanoseconds: 80_000_000)
            }

            guard !Task.isCancelled else { return }
            let matches = await Task.detached(priority: .userInitiated) {
                Self.filterFiles(allFiles, matching: query)
            }.value
            guard !Task.isCancelled else { return }

            await MainActor.run {
                self?.filteredFiles = matches
                self?.filteredFilesRevision += 1
            }
        }
    }

    private nonisolated static func filterFiles(_ files: [RepositoryFile], matching query: String) -> [RepositoryFile] {
        let terms = query
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)

        guard !terms.isEmpty else { return files }

        return files.filter { file in
            terms.allSatisfy { file.searchPath.contains($0) }
        }
    }
}
