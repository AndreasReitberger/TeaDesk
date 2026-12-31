# GiteaDesktop
A desktop application to work with Gitea repositories

This independent Flutter client currently targets Windows x64. The user interface is in German.

## Getting started

Install Git for Windows on PATH and configure your Git identity. For development, install Flutter and Visual Studio with the Desktop development with C++ workload. The initial build used Flutter 3.50.4.

```powershell
flutter pub get
flutter test
flutter run -d windows
flutter build windows --release
```

Keep the complete `build/windows/x64/runner/Release` directory together when distributing `gitea_desktop.exe`.

## Workflow

- **Öffnen** opens a trusted local Git working tree. Git uses local configuration and hooks. The app remembers up to ten recent paths.
- **Klonen** lists repositories using a Gitea HTTPS base URL and a personal access token with repository read access. Only same-origin HTTPS clone URLs are offered. The token is used in memory for the list. Configure Git credentials separately for private remotes.
- Select a file to inspect its diff. Use **+** and **−** to stage and unstage changes. A commit includes the entire index, including changes staged outside the app.
- Switch or create local branches using the branch menu. Pull is fast-forward only. For a new branch, set the upstream in a terminal if required, e.g. `git push -u origin HEAD`.
- **Verlauf** displays the latest 100 commits. Refresh manually after external changes.

## Upstream and licensing

The Flutter code builds on the TeaDesk prototype. Repository discovery in
[`lib/services.dart`](lib/services.dart) adapts the paginated listing and missing-owner
filter from [Gitea Desktop, streamUserRepositories](https://github.com/FOUNDATION-AI-BASED/gitea-desktop-dev/blob/d1bcbfda074298e6d849a83d189c4457a5ae4f05/app/src/lib/api.ts#L1032-L1059).
The Dart implementation additionally validates clone URLs and detects repeated pages.
The Electron runtime, React UI and upstream branding are excluded.

See [Apache 2.0](LICENSE) for this project and [the upstream MIT notice](LICENSE.upstream) for the adapted logic.
