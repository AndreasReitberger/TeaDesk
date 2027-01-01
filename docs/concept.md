# TeaDesk – Desktop Client for Gitea

TeaDesk is an independent, open-source Flutter client for people who work with repositories hosted on Gitea. The goal is to let a developer go from finding a project on a self-hosted server to reviewing and pushing a commit without leaving the desktop app.

## First release

Milestone `0.0.1` covers the first GitHub release. Keep the application version in [pubspec.yaml](../src/pubspec.yaml) at `0.0.1` until that release is published. Use commit IDs to distinguish development builds.

## Independence and rights

This is an unofficial community project. We have no partnership or affiliation with GitHub or Gitea. Neither GitHub nor Gitea sponsors, endorses or maintains this project.

We claim no ownership of GitHub or Gitea or any rights to their names, trademarks or logos. These belong to their respective owners. References to GitHub and Gitea identify services, compatibility and source material. Hosting the source on GitHub and using the Gitea API do not imply a partnership.

The project's own code is available under the [Apache License 2.0](../LICENSE). The adapted repository discovery logic retains its [upstream MIT notice](../LICENSE.upstream). The [README](../README.md#upstream-and-licensing) identifies the source revision.

## The first workflow

Consider a developer fixing a bug on a team’s private Gitea instance. They need to find the repository, check what will be committed and share the fix. Each step should leave the repository usable from an editor or terminal.

1. **Find the project.** Enter the server’s HTTPS base URL and a read token, search the repository list and select a parent folder for the clone. Developers with an existing checkout can open it directly.
2. **Prepare the change.** Create or select a local branch. Edit files in the preferred editor and refresh the working tree in the app.
3. **Review the commit.** Inspect the diff and stage individual files. A file can have both staged and unstaged changes. Show each version separately so the developer can see which edits will be included.
4. **Commit and share.** Commit the full Git index, including changes staged in another tool. Fetch remote updates, pull when a fast-forward is possible and push to the configured upstream.
5. **Verify the result.** Inspect the branch history and commit diff. History loads 100 commits at a time and filters the loaded entries by subject, author, date or SHA.

## Design and data boundaries

| Component | Responsibility | Current boundary |
| --- | --- | --- |
| [Flutter interface](../src/lib/main.dart) | Repository selection, file lists, diffs, history and command feedback | English by default on Windows x64. The toolbar switches between English and German and remembers the selection locally. The app remembers up to ten recent paths locally. |
| [Git integration](../src/lib/services.dart) | Run the installed Git executable and read the working tree, index and history | Git handles transport credentials, local configuration and hooks. Only open trusted repositories. |
| [Gitea integration](../src/lib/services.dart) | Read pages from `/api/v1/user/repos` and filter clone URLs | The API token stays in memory. Requests do not follow redirects. Only HTTPS clone URLs on the server’s origin are offered. |

Local inspection, staging and commits should remain available when the server is offline. Short-lived use of API tokens covers discovery, publishing and pull requests. A private clone or push can therefore require a separate Git sign-in.

## Handling interruptions

- **A repository is missing from the list.** Check the server base path, token permissions and clone URL. Entries without an owner and clone URLs on another origin are filtered out.
- **A branch has no upstream.** Use Publish branch to set an upstream on origin.
- **Local and remote history have diverged.** Pull stops because it uses `--ff-only`. Fetch and inspect the other branch. Choose merge or rebase with a clean worktree. The app must never automatically force-push or discard local changes.

## Desktop coverage

The [desktop workflow guide](https://docs.github.com/en/desktop) is a usability reference. TeaDesk uses its own Flutter components. [Workspace](../src/lib/workspace.dart) reads Git state, prepares partial patches and calls Gitea. [DiffPane](../src/lib/diff_pane.dart) and [ImageDiff](../src/lib/image_diff.dart) render changes.

The current implementation covers everyday repository, branch, commit and sync operations. It does not yet include every GitHub Desktop feature. Outstanding areas include interactive commit reordering and squashing of existing history, Git LFS setup, account sign-in and secure credential storage, background fetch, in-app reviews, checks and notifications, visual conflict resolution, editor discovery and update distribution. GitHub-specific service features need Gitea equivalents.

## Proposed milestones

These are planned improvements. The [README](../README.md#workflow) describes the commands available today.

| Priority | Goal | Completion check |
| --- | --- | --- |
| 1 | Verify the Gitea connection | On a disposable Gitea instance, list public and private repositories across several pages, clone a private repository, push a test branch and verify it on the server. Repeat with a revoked token and check the error message. |
| 2 | Improve everyday Git operations | Add guided handling of divergence and a visual conflict editor. |
| 3 | Support several accounts | Switch between two servers, store credentials only with explicit consent in the operating system’s credential store and remove them on sign-out. |
| 4 | Add collaboration tools | Extend the pull request list with reviews, check status, pagination and cross-fork creation. |
| 5 | Expand platform support | Validate file selection, Git execution, authentication and packaging on Linux and macOS before advertising support. |
