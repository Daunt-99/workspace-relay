# 3. Build and test

```sh
xcodegen generate
xcodebuild -project WorkspaceRelay.xcodeproj -scheme WorkspaceRelay \
  -destination 'platform=macOS' -derivedDataPath DerivedData CODE_SIGNING_ALLOWED=NO test
```

For live checks, run the signed-to-run-locally Debug app from Xcode with synthetic
projects. macOS marks permissions by app identity: grant them manually. The workflow
does not inspect real browser tabs or editor files on a developer's machine.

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
