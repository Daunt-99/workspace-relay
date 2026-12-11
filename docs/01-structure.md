# 1. Xcode project structure
```
project.yml                  XcodeGen project, targets, dependency and test scheme
Sources/App/                 NSStatusItem, SwiftUI, capture and restore orchestration
Sources/Core/                Project detection, tab scoring, snapshots and GRDB
Tests/CoreTests/             Focused regression tests
.github/workflows/macos.yml   macOS build and test job
docs/                        Setup, privacy, manual testing and release
```
Generate and open the project with `brew install xcodegen && xcodegen generate && open WorkspaceRelay.xcodeproj`. Install full Xcode first and launch it once to install its components. No Dock icon: the app uses `LSUIElement` and an AppKit `NSStatusItem`, not a Dock-backed launcher.
