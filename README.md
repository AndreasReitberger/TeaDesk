<img src="src/assets/teadesk.png" alt="TeaDesk" width="128">

# TeaDesk – Desktop Client for Gitea

TeaDesk is an independent, open-source Flutter application for working with Git repositories hosted on Gitea. You can browse a self-hosted instance, clone a repository, review changes and push commits from one desktop window.

> **Independent community project**
>
> This is an unofficial client. We have no partnership or affiliation with GitHub or Gitea. Neither GitHub nor Gitea sponsors, endorses or maintains this project.
>
> We claim no ownership of GitHub or Gitea or any rights to their names, logos or trademarks. These belong to their respective owners. We use the names to identify the services and describe compatibility.

## Download for Windows

**[Download TeaDesk 0.0.1 for Windows x64](https://github.com/AndreasReitberger/TeaDesk/releases/download/0.0.1/TeaDesk-0.0.1-windows-x64.zip)** · [Release notes and SHA-256 checksum](https://github.com/AndreasReitberger/TeaDesk/releases/tag/0.0.1)

1. Install [Git for Windows](https://gitforwindows.org/) and make sure `git --version` works in PowerShell.
2. Extract the entire ZIP to a folder. Keep `TeaDesk.exe`, the DLLs and the `data` folder together. This first build is unsigned.
3. Launch `TeaDesk.exe`. Choose **Open folder** for a local repository or **Clone from Gitea** to browse your server.

TeaDesk starts in English. Use the flag menu to switch to **Deutsch**. The app remembers your choice. Native file dialogs and Git output may follow your system settings.

## Screenshots

### Review changes before committing

Select a file to see its diff. Stage a whole file with the checkbox, use **Stage hunk** for a group of edits or click a changed line number to stage just that line.

![TeaDesk Changes view showing four changed files and a highlighted Dart diff with a Stage hunk action](docs/screenshots/changes.png)

### Explore commit history

Search by commit message, author or SHA. Select a commit to see who made it and what changed.

![TeaDesk History view with five commits and the selected commit's details and diff](docs/screenshots/history.png)

Both screenshots show the sample repository `trail-notes` in the English dark theme.

## Build from source

Open [src/](src/) as the Flutter project in your IDE. All desktop platforms share one package, the Dart code and tests. The Windows runner lives in [src/windows/](src/windows/). Version 0.0.2 adds experimental [Linux](src/linux/) and [macOS](src/macos/) runners. The published Windows release remains 0.0.1.

Install Git on PATH and configure your Git identity. For Windows development, install Flutter and Visual Studio with the Desktop development with C++ workload. The initial build used Flutter 3.50.4. Run these commands from the repository root.

```powershell
Set-Location src
flutter pub get
flutter test
flutter run -d windows
flutter build windows --release
```

Keep the complete `src/build/windows/x64/runner/Release` directory together when distributing `TeaDesk.exe`, including both license files.

See the [project concept](docs/concept.md) for design decisions, limitations and planned features.

### Linux and macOS development builds

Install Flutter and Git on the target OS. On Ubuntu install Clang, CMake, Ninja, pkg-config, GTK 3 development headers and liblzma-dev. On macOS install Xcode and the command line tools. From `src/`, run `flutter pub get` and then `flutter build linux --release` or `flutter build macos --release` on the respective host.

The [desktop workflow](.github/workflows/desktop.yml) packages each build with both license notices. These archives are for testing. The macOS app uses the App Sandbox. Verify Git subprocesses and access to selected folders on a Mac before relying on them.

### External links in 0.0.2

The code icon in the top bar opens the TeaDesk project on GitHub. TeaDesk shows the destination before handing a link to the browser or VS Code. Cancel or dismiss the dialog to stay in TeaDesk.

## Translations

Edit [English](src/lib/l10n/app_en.arb) and [German](src/lib/l10n/app_de.arb) together. Run `flutter gen-l10n` in `src/` to regenerate the localization classes. Generated files are ignored by Git.

## Workflow

- **Current repository** opens a trusted checkout, creates a new repository in a new folder or clones from Gitea, HTTPS or an SSH address such as `git@host:owner/project.git`. You can drop a repository folder onto the window. Pin frequently used repositories in the menu.
- **Current branch** switches branches, creates and renames branches, tracks remote branches and deletes merged local branches. Compare your branch with a selected base, merge, squash into the index or rebase. Review the target before rewriting history.
- **Sync** shows incoming and outgoing counts relative to the local tracking ref. Fetch to update them. The primary action changes to Pull, Push or Publish branch as needed. Pull uses fast-forward only. Use the overflow menu to choose a command explicitly.
- **Changes** filters paths and stages or unstages files with checkboxes. A mixed checkbox means the file has both staged and unstaged edits. Click a changed line number or a hunk button for partial staging in ordinary tracked text files. Turn off whitespace filtering before staging individual lines. The commit includes the whole index, including changes staged outside TeaDesk.
- **Diff** switches between unified and split views. Selected image files can be compared before and after a change. The restore button saves a file’s pending changes to a stash. Use the overflow menu to inspect, apply or drop a stash.
- **Commit** accepts a summary, description and co-author trailers. Amend replaces the tip commit. Use **History** to search the loaded commits, inspect individual files, copy a SHA, create a branch or tag, cherry-pick onto a branch, revert or check out a commit. Undo moves the branch back one commit and keeps the changes staged. Only undo unpublished commits.
- **Conflicts** are resolved in an external editor. Mark each resolved file, then continue or abort a supported Git operation. Aborting can discard manual conflict resolutions.

### Gitea

Use **Publish repository** to create a private repository and set origin. **Publish branch** uploads the commits separately. You can also configure an existing origin. The overflow menu lists up to 50 open pull requests or issues, opens the issue form in your browser and checks out pull requests from compatible servers. Create a pull request from a published branch after pushing its commits.

In **Clone from Gitea**, enter the HTTPS base URL, such as `https://git.example.org` or `https://192.0.2.10:3300`. For a self-hosted instance, the shield icon lets you choose a trusted PEM certificate for the repository list. Changing the server or closing the dialog clears this selection. Git uses its own certificate settings for cloning.

Verify the server address before entering a token. The app uses a fresh in-memory token per API operation. Use only permissions needed for the action. Repository and pull request creation require write access. Git uses its own credentials for transport. Gitea links assume the origin identifies the web host and repository path.

### Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| Ctrl+O | Open folder |
| Ctrl+1 / Ctrl+2 | Changes / History |
| Ctrl+Enter | Commit from Changes |
| F5 | Refresh the active repository |

TeaDesk refreshes when the window regains focus. The toolbar also offers light and dark themes. Language, theme, pinned repositories and up to ten recent paths are stored locally.

## Upstream and licensing

Repository discovery in
[`src/lib/services.dart`](src/lib/services.dart) adapts the paginated listing and missing-owner
filter from [Gitea Desktop, streamUserRepositories](https://github.com/FOUNDATION-AI-BASED/gitea-desktop-dev/blob/d1bcbfda074298e6d849a83d189c4457a5ae4f05/app/src/lib/api.ts#L1032-L1059).
The Dart implementation additionally validates clone URLs and detects repeated pages.
The Electron runtime, React UI and upstream branding are excluded.

See [Apache 2.0](LICENSE) for this project and [the upstream MIT notice](LICENSE.upstream) for the adapted logic.
