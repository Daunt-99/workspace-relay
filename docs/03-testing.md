# 3. Build and test

```sh
xcodegen generate
xcodebuild -project WorkspaceRelay.xcodeproj -scheme WorkspaceRelay \
  -destination 'platform=macOS' -derivedDataPath DerivedData CODE_SIGNING_ALLOWED=NO test
```

For live checks, run the signed-to-run-locally Debug app from Xcode with synthetic
projects. macOS marks permissions by app identity: grant them manually. The workflow
does not inspect real browser tabs or editor files on a developer's machine.

## Create a synthetic workspace

From the repo root, run `fixture="$(bash scripts/create-smoke-fixture.sh)"` and
`printf '%s\n' "$fixture"` to see the new directory. It contains two independent
Git repos, `relay-alpha` and `relay-beta`. The script does not open an app, start a
server, or contact the fake example remotes.

1. Open `relay-alpha/ui` and `relay-alpha/services` in separate editor windows.
   Both have a `shared.swift`. Use `relay-beta` as the second project.
2. Open a Terminal tab in a fixture repo. If Python 3 is available, start a local
   preview using `python3 -m http.server 8311 --bind 127.0.0.1 --directory "$fixture/relay-alpha"`.
   Open `http://127.0.0.1:8311` in normal Chrome while working on relay-alpha and
   let two capture samples pass. Open `http://127.0.0.1:8311/?scope=private-fixture` only in a private window.
   That distinct URL must not appear after restoring the project.
3. To check exclusion, apply `127.0.0.1` in Never capture. For repeat restore,
   clear that exclusion, save a new snapshot and verify that already-open allowed
   tabs and matching terminal directories are not opened again.
4. Stop the local preview with Ctrl-C. Remove only the fixture directory printed
   above when you finish. Do not push these fixture repos or upload snapshot data.

| Check | Expected |
|---|---|
| Open a repo in VS Code and a second repo in Cursor | Separate projects after the debounce |
| Open two recognized subfolder workspaces in one repo | One project; restore opens the saved workspace paths rather than replacing them with the Git root |
| Focus a repo in Terminal and in iTerm2 with multiple tabs | Detected roots come from working directories, not shell history |
| Open repo-matching tabs in Chrome and open unrelated normal and incognito tabs | Only attributed normal tabs appear on restore; inspect the SQLite snapshot for test private URLs |
| Type a domain and app in the blocklist fields without applying | No capture policy or saved rows change while editing |
| Click **Apply Exclusions** | Subsequent snapshots exclude the specified apps/domains and saved matches are purged |
| Close test workspaces, restore from the menu, then via hotkey | Apps and saved files/dirs reopen; normal Chrome appears separately |
| Save on a second monitor, disconnect it, then restore | Window positions are clamped to the main visible area |
| Open two editor windows with the same filename from different folders, then restore one | AXDocument chooses the intended window when available; an ambiguous window is not moved |
| Open Chrome, leave iTerm2 closed, and request Automation | Settings shows the result for Chrome and asks you to open iTerm2 first |
| Deny automation in a clean test account | App reports partial restore; other integrations remain usable |
| Restore after closing a project and then switch between two known repos | Closed project stays restorable; switching prompts are rate-limited |
| While a saved tab and cwd are already open, restore the same project again | Only missing normal Chrome URLs and terminal cwd sessions are opened; existing and incognito tabs are not moved |

For an isolated data wipe use Settings → Clear All Snapshots. Do not include
screenshots, SQLite data, URLs or filesystem paths from real projects in GitHub.
