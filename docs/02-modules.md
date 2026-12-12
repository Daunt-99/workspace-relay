# 2. Modules and privacy

- **Capture** (`Sources/App/Integrations.swift`): activation notifications and a
  10-second observation timer, AX app/window/document and position metadata, Chrome
  Apple Events (checks mode before reading anything private), terminal session cwd,
  and editor folder matching against local editor workspace descriptors. Unsupported
  apps are ignored. Chrome private or unknown modes are skipped; Safari and Arc are
  not in scope.
- **Project detection** (`Sources/Core/ProjectDetection.swift`): canonical local Git
  roots via `git rev-parse --show-toplevel`. Tab weights are remote repository
  path 10, learned localhost port 6, repo name in title 4, and focus overlap up to
  3. Focus time is measured across consecutive samples for new URLs; closed tabs
  and stalled samples do not contribute. Weak or tied results stay unassigned. The Git remote is read locally and no
  connection to the remote is made.
- **Storage** (`Sources/Core/SnapshotStore.swift` and `Coordinator.swift`): GRDB's
  SQLite database stores one rolling row per root in Application Support. Changed
  observations debounce independently; unchanged snapshots don't rewrite the database.
  A confirmed transition to a saved project updates its last-active time separately
  without rewriting its captured layout. When capture isn't available, retained snapshots
  are not erased. Exclusions prevent stored and restored access, and clicking **Apply Exclusions** removes matching items already in the database.
  Typing in the fields alone does not change capture or remove records. Chrome retrieves only
  normal-window tab metadata; domains are filtered before storage and scoring. Use
  the app blocklist or pause capture to avoid reading a supported app altogether.
- **Restore** (`Sources/App/Restore.swift`): reopens each verified editor workspace and its active document, separate
  terminal sessions rooted in saved directories, and normal Chrome windows grouped
  by their saved window. Display-relative geometry is bounded to the visible screen;
  the primary display is used when the saved display is no longer present. AX window
  matching is intentionally conservative so unrelated windows aren't resized.
- **UI** (`AppMain.swift`, `Preferences.swift`, `HotKey.swift`): menu bar, settings,
  permission onboarding, pause, local data deletion, restore suggestions with a
  cooldown and a registered Carbon hotkey. The program does not record keystrokes.

Limitations: multi-pane terminals are reopened into new sessions, not recreated
pane-for-pane. Editor tab state, unsaved text, remote SSH shell directories, virtual
desktops, minimized/fullscreen state and Chrome profiles are not restored. Browser
attribution is heuristic. A VS Code/Cursor window without a valid AX document or
uniquely matching workspace descriptor may be missed. Chrome bounds are applied via
Chrome's own scripting interface so AX never reads an incognito title. If another
existing window prevents a reliable AX match, geometry may not be applied.

The SQLite contents may contain local paths and normal browser URLs; they are not
additionally encrypted by the app. File permissions, FileVault and operating system
backups are separate protections. No snapshot data is used for software updates.

Applying exclusions or clearing local snapshots invalidates pending restore work
and older suggestions. Operations already sent to another app are not undone.

If the database cannot be opened and filtered at startup, capture stays off
for the session. The menu and Settings report that local storage is unavailable.
The app does not fall back to transient snapshots or claim it cleared the database.

Editor restore resolves saved paths to their current local targets and verifies
that each still belongs to the same Git checkout, including linked worktrees.
An unavailable workspace can fall back to a verified project root; an unavailable
document is reported rather than opened. Window positions are applied only when
the editor window's document or workspace identity can be verified.
