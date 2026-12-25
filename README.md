# Workspace Relay

A macOS 13+ Swift/SwiftUI menu bar workspace restorer for Git projects. No account,
cloud sync, or telemetry. Accessibility and Automation are opt-in. The application
uses an AppKit `NSStatusItem` behind its SwiftUI interface and has no Dock icon.

## Build, then try it

1. Install **full Xcode**, launch it once, and install its additional components.
   If `xcode-select -p` points at Command Line Tools, select Xcode under
   **Xcode → Settings → Locations → Command Line Tools**, or prefix the commands
   below with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.
2. Install XcodeGen (`brew install xcodegen`). From the repository root run
   `xcodegen generate && open WorkspaceRelay.xcodeproj`. The app, core framework,
   shared test scheme, GRDB, and Sparkle are declared in `project.yml`.
3. In Xcode choose the **WorkspaceRelay** scheme and **My Mac**. For a local build,
   use **Sign to Run Locally** in Signing & Capabilities if Xcode asks. Press
   **⌘R** to launch and **⌘U** for tests. If your developer setup uses a different
   Xcode path, substitute it above. Git must be present in the platform tooling.
4. In the first-run window request Accessibility. In macOS System Settings, enable
   Workspace Relay under **Privacy & Security → Accessibility**. Open Chrome,
   Terminal or iTerm2 and request Automation in the setup window for the apps you
   want to include; approve each system prompt. If a permission is stuck after a
   rebuild, quit the app, remove its old entry, run the newly built app and re-add
   it. Click **Start Capturing** when ready.
5. Open a local Git repo in VS Code, Cursor, Terminal or iTerm2. Open a related
   Chrome tab, for example its GitHub repo. Leave the workspace stable for the
   configured delay (30 seconds by default, plus up to one 10-second poll). Use the
   menu's **Restore** button or **⌃⌥⌘R** to restore the detected or most recent project.

See [project structure](docs/01-structure.md), [design and limitations](docs/02-modules.md),
[manual QA](docs/03-testing.md), and [Developer ID, notarization, and Sparkle](docs/04-release.md).

**Status:** implementation preview. Neither a signed build nor a live
Accessibility/Automation smoke test is implied by a source checkout. The macOS
workflow runs Xcode tests when installed in GitHub Actions.
