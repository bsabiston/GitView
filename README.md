# GitView

GitView is a small read-only macOS app for browsing the history of a single file in a local Git repository.

## Build

```bash
./scripts/build_app.sh
```

The app bundle is created at:

```text
build/GitView.app
```

You can also run the development build directly:

```bash
swift run GitView
```

## Features

- Choose a local Git repository and remember it for next launch.
- Search all tracked files, including files that are not currently modified.
- Show commits that touched a selected file using `git log --follow`.
- Show date, short hash, author, and commit message.
- Toggle between full file contents and diff.
- Highlight changed lines in full-file view and additions/deletions in diff view.
- Open the selected historical version in your default external editor.
- Read-only: no checkout, commit, reset, stash, branch, merge, push, or pull UI.
