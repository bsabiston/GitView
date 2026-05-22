import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = AppViewModel()

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            mainContent
            Divider()
            statusBar
        }
        .alert("GitView", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .onChange(of: viewModel.mode) { _ in
            viewModel.refreshDocument()
        }
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            Button {
                viewModel.chooseRepository()
            } label: {
                Label("Choose Repository", systemImage: "folder")
            }
            .buttonStyle(.borderedProminent)

            VStack(alignment: .leading, spacing: 2) {
                Text("Repository")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(viewModel.repoDisplayName)
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()
        }
        .padding(12)
        .background(.bar)
    }

    private var mainContent: some View {
        NavigationSplitView {
            fileSidebar
                .navigationSplitViewColumnWidth(min: 260, ideal: 320)
        } content: {
            commitList
                .navigationSplitViewColumnWidth(min: 300, ideal: 360)
        } detail: {
            versionPane
        }
    }

    private var fileSidebar: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search tracked files", text: $viewModel.searchText)
                    .textFieldStyle(.plain)
            }
            .padding(9)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            .padding(12)

            FileTableView(
                files: viewModel.filteredFiles,
                selectedFile: viewModel.selectedFile,
                revision: viewModel.filteredFilesRevision,
                onSelect: { viewModel.selectFile($0) }
            )
            .overlay {
                if viewModel.isLoadingFiles {
                    ProgressView("Loading files...")
                } else if viewModel.files.isEmpty {
                    EmptyStateView(
                        title: "No Files",
                        systemImage: "doc.text.magnifyingglass",
                        description: "Choose a repository with tracked files."
                    )
                }
            }
        }
    }

    private var commitList: some View {
        VStack(spacing: 0) {
            HStack {
                Text("File History")
                    .font(.headline)
                Spacer()
                if viewModel.isLoadingCommits {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .padding(12)

            List {
                ForEach(viewModel.commits) { commit in
                    Button {
                        viewModel.selectCommit(commit)
                    } label: {
                        CommitRow(commit: commit)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                    .listRowBackground(
                        Group {
                            if viewModel.selectedCommit == commit {
                                Color.accentColor.opacity(0.16)
                            } else {
                                Color.clear
                            }
                        }
                    )
                }
            }
            .overlay {
                if viewModel.selectedFile == nil {
                    EmptyStateView(
                        title: "Select a File",
                        systemImage: "clock.arrow.circlepath",
                        description: "Pick any tracked file to see every commit that changed it."
                    )
                } else if !viewModel.isLoadingCommits && viewModel.commits.isEmpty {
                    EmptyStateView(
                        title: "No Commits",
                        systemImage: "exclamationmark.magnifyingglass",
                        description: "No history was found for this file."
                    )
                }
            }
        }
    }

    private var versionPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("View", selection: $viewModel.mode) {
                    ForEach(VersionMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)

                selectedCommitSummary

                Spacer()

                Button {
                    viewModel.openSelectedVersionExternally()
                } label: {
                    Label("Open This Version", systemImage: "arrow.up.forward.app")
                }
                .disabled(viewModel.selectedCommit == nil || viewModel.selectedCommit?.deletedAtCommit == true)
            }
            .padding(12)
            .background(.bar)

            ZStack {
                HighlightedTextView(document: viewModel.document, mode: viewModel.mode)
                    .opacity(viewModel.isLoadingDocument ? 0.35 : 1)

                if viewModel.isLoadingDocument {
                    ProgressView("Loading version...")
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private var selectedCommitSummary: some View {
        Group {
            if let commit = viewModel.selectedCommit {
                VStack(alignment: .leading, spacing: 2) {
                    Text(commit.message)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    Text("\(commit.shortHash) · \(commit.author) · \(formattedDate(commit))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                Text("Select a commit")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var statusBar: some View {
        HStack {
            Text(viewModel.statusText)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            Text("Read-only")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.green)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.green.opacity(0.12), in: Capsule())
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.bar)
    }

    private func formattedDate(_ commit: FileCommit) -> String {
        guard let date = commit.date else { return commit.rawDate }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}

private struct EmptyStateView: View {
    let title: String
    let systemImage: String
    let description: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 34))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            Text(description)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 260)
        }
        .padding(24)
    }
}

private struct CommitRow: View {
    let commit: FileCommit

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(commit.shortHash)
                    .font(.system(.caption, design: .monospaced).weight(.semibold))
                    .foregroundStyle(.blue)
                Spacer()
                Text(formattedDate)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(commit.message)
                .font(.body)
                .lineLimit(2)

            HStack(spacing: 6) {
                Text(commit.author)
                if commit.deletedAtCommit {
                    Text("Deleted")
                        .foregroundStyle(.red)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var formattedDate: String {
        guard let date = commit.date else { return commit.rawDate }
        return date.formatted(date: .numeric, time: .shortened)
    }
}
