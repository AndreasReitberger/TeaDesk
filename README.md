# TeaDesk – Desktop Client for Gitea

TeaDesk is an independent, open-source Flutter application for working with Git repositories hosted on Gitea. You can browse a self-hosted instance, clone a repository, review changes and push commits from one desktop window.

> **Independent community project**
>
> This is an unofficial client. We have no partnership or affiliation with GitHub or Gitea. Neither GitHub nor Gitea sponsors, endorses or maintains this project.
>
> We claim no ownership of GitHub or Gitea or any rights to their names, logos or trademarks. These belong to their respective owners. We use the names to identify the services and describe compatibility.

## Project status

**Version 0.0.1** is in development. The app version stays at `0.0.1` through the first GitHub release.

The current prototype targets Windows x64. TeaDesk starts in English. Use the flag menu next to TeaDesk to switch between **English** and **Deutsch**. The language changes immediately and is saved locally. Native file dialogs and Git output may follow system settings. You can open a local repository without a Gitea account. The Gitea repository browser requires HTTPS and a personal access token.

Local Git workflows have automated tests. End-to-end verification against a live Gitea instance is still pending. See the [project concept](docs/concept.md) for design decisions, limitations and planned features.

## Getting started

Open [src/](src/) as the Flutter project in your IDE. All desktop platforms share one package, the Dart code and tests. The Windows runner lives in [src/windows/](src/windows/). Future Linux and macOS runners will live alongside it.

Install Git for Windows on PATH and configure your Git identity. For development, install Flutter and Visual Studio with the Desktop development with C++ workload. The initial build used Flutter 3.50.4. Run these commands from the repository root.

```powershell
Set-Location src
flutter pub get
flutter test
flutter run -d windows
flutter build windows --release
```

Keep the complete `src/build/windows/x64/runner/Release` directory together when distributing `TeaDesk.exe`, including both license files.

## Translations

Edit [English](src/lib/l10n/app_en.arb) and [German](src/lib/l10n/app_de.arb) together. Run `flutter gen-l10n` in `src/` to regenerate the localization classes. Generated files are ignored by Git.

## Workflow

- **Open** opens a trusted local Git working tree. Git uses local configuration and hooks. The app remembers up to ten recent paths.
- **Clone** lists repositories using a Gitea HTTPS base URL and a personal access token with repository read access. Only same-origin HTTPS clone URLs are offered. The token is used in memory for the list. Configure Git credentials separately for private remotes.
- Select a file to inspect its diff. Use **+** and **−** to stage and unstage changes. A commit includes the entire index, including changes staged outside the app.
- Switch or create local branches using the branch menu. Pull is fast-forward only. For a new branch, set the upstream in a terminal if required, e.g. `git push -u origin HEAD`.
- **History** displays the latest 100 commits. Refresh manually after external changes.

## Upstream and licensing

Repository discovery in
[`src/lib/services.dart`](src/lib/services.dart) adapts the paginated listing and missing-owner
filter from [Gitea Desktop, streamUserRepositories](https://github.com/FOUNDATION-AI-BASED/gitea-desktop-dev/blob/d1bcbfda074298e6d849a83d189c4457a5ae4f05/app/src/lib/api.ts#L1032-L1059).
The Dart implementation additionally validates clone URLs and detects repeated pages.
The Electron runtime, React UI and upstream branding are excluded.

See [Apache 2.0](LICENSE) for this project and [the upstream MIT notice](LICENSE.upstream) for the adapted logic.
