# Contributing to Workspace Relay

1. Start with an issue for a bug, feature, or milestone. Check for duplicates first.
2. Branch from current `main`. Push small, reviewable commits as work is ready.
3. Open a pull request to `main`; describe the change, the tests actually run, and any remaining risks. Use `Closes #N` when the PR fully resolves the issue, or `Refs #N` when it doesn't.
4. Verify the macOS build and tests on the exact current PR head. Don't bypass failing checks, unresolved conflicts, or required reviews.
5. Squash merge ready pull requests. Do not push directly to `main`. Follow up on failures found by the post-merge build.

The CI run on a pull request is the merge gate; a separate run checks `main` after merge. A branch without a PR does not trigger a duplicate macOS run.

Use synthetic repos and browser tabs for testing. Do not commit snapshots, private paths or URLs, certificates, API keys, notarization credentials, or Sparkle private keys. Follow the manual scenarios in [docs/03-testing.md](docs/03-testing.md) and report live permission testing separately from CI.
