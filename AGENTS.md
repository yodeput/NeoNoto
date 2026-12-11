# AGENTS.md

## Scope and working agreement

- This file applies to the whole repository. Follow the user's latest instructions when they refine the workflow below.
- **Do not commit or push until the user explicitly asks.** Keep changes local and reviewable; do not publish a release or push tags as part of routine implementation.
- Other agents may be editing this working tree. Establish file ownership, inspect existing changes, and preserve unrelated edits. Do not reset or clean the tree to make a task easier.
- Distinguish code written, builds completed, and behavior verified in the running app. Do not report UI work as finished while the user is still running an older build.

## Project

NeoNoto is a native macOS plain-text editor, forked from Noto under GPLv3. The app uses Swift 5 language mode, AppKit, XIB resources, and a small Objective-C text-system bridge. The app deployment target is macOS 12.0.

- Open/build `NeoNoto.xcodeproj`; dependencies use Swift Package Manager, not CocoaPods.
- Shared schemes: `NeoNoto` and `NeoNoto (AppStore)`. Both produce an app named `NeoNoto.app`.
- The regular target includes Sparkle behind the `SPARKLE` compilation condition; the App Store variant excludes it.
- `Vendor/CCNPreferencesWindowController` is a local SPM package. `NeoNoto/Vendor` contains the vendored About window. Preserve vendored license files and upstream attribution.

## Code map

The single-window UI is being developed in the working tree. Verify implementation details before changing these boundaries.

| Area | Location | Responsibility |
| --- | --- | --- |
| Application entry | `NeoNoto/Application/AppDelegate.swift` | Launch/reopen behavior, preferences, About, app actions |
| Document model | `NeoNoto/Documents/Document.swift` | File contents, encoding, saves, undo and file watching |
| Open-document session | `NeoNoto/Documents/DocumentSession.swift` | Independent documents, active editor and draft lifecycle |
| Main window | `NeoNoto/Workspace/WorkspaceWindowController.swift` | Document-less shell, split view and native toolbar |
| Editor integration | `NeoNoto/Editor/EditorViewController.swift` | Editor actions, themes, metrics and HUD |
| Window actions | `NeoNoto/Workspace/WorkspaceWindow.swift` | Native window and active-document action forwarding |
| Toolbar | `NeoNoto/Workspace/Toolbar` | Native toolbar items, customization and validation |
| Shell and panel | `NeoNoto/Workspace/Layout` | Shared translucent background and inset editor panel |
| Sidebar | `NeoNoto/Workspace/Sidebar/FilesSidebarController.swift` | Draft/recent rows, search, New Document and Settings |
| Text rendering | `NeoNoto/Editor/Views`, `NeoNoto/Editor/TextSystem` | Editor, ruler, custom layout manager and text storage |
| View controllers | `NeoNoto/Editor/InfoBar`, `NeoNoto/Preferences`, `NeoNoto/Printing` | Info bars, preferences and printing |
| Resources | `NeoNoto/Resources`, localized XIBs beside their controllers | XIBs, plists, entitlements, help and acknowledgements |
| Tests | `Unit Tests` | Separate XCTest suites for rendering, document sessions, workspace layout and indentation |
| Distribution | `.github/workflows`, `scripts/generate-cask.sh` | CI, DMGs, Sparkle appcast and Homebrew cask generation |

## Document workflow contract

- Launch the main app window and sidebar without automatically opening a recent file, creating an Untitled document, or displaying a blocking Open panel. Show an empty editor/welcome state until an explicit action.
- The sidebar acts as tabs inside **one window**. Selecting a document changes the editor panel rather than creating another window.
- New Document creates an independent draft row above the Recent group. Support multiple drafts with distinct Untitled names.
- Preserve every document's text, undo history, selection/caret, scroll position, encoding and dirty state when switching rows. Do not overwrite one shared text buffer with another document's contents.
- After a successful save, move the draft into Recent using its saved filename/URL without duplicating its row or losing editor state. Cancelled or failed saves leave the draft intact.
- A saved file with new edits stays in Recent with its modified state; the draft group is for documents without a file URL.
- Reuse an already-open document when its URL is selected again. Explicit Open/Finder requests should enter the same document session.
- Search filters real draft/recent filenames. New Document and Settings must invoke real application actions. Do not populate the UI with fabricated recent files.
- Closing a document or quitting must preserve native save/discard/cancel behavior for all unsaved edits.

## Native UI and rendering

- Prefer standard AppKit structure and controls: `NSSplitViewController`, sidebar lists, `NSSearchField`, `NSToolbar`, `NSScrollView`, and native document panels. Keep the sidebar search/list and pinned New Document/Settings footer functional.
- Use actual `NSGlassEffectView` on macOS 26+ with content installed through `contentView`. Use a native `NSVisualEffectView` fallback on older supported systems. Guard newer APIs with availability checks.
- Let native components handle materials, active/inactive states and accessibility. Preserve custom editor themes and explicitly configured fonts.
- Keep native traffic lights, document titles, toolbar customization, sidebar toggling and fullscreen behavior. Avoid private AppKit subview hierarchy hacks.
- Use the scroll view's native scroll-edge behavior with appropriate safe-area/content insets. Verify the first and last lines remain reachable and ruler numbers align during wrapping and scrolling.
- **Never fill an unbounded dirty rectangle.** On newer macOS it may extend beyond the view. Confine custom background, separator and gutter drawing to `dirtyRect.intersection(bounds)` or an equivalent explicit clip. This previously caused the gutter/separator to cover the editor and hide text.
- Retain the custom `EditorLayoutManager` and `MetricsTextStorage` relationships. Preserve the immutable string snapshots used by indentation operations; a bridged `NSString` can remain a live view of mutable storage.

## Build and test

Run commands from the repository root with Xcode selected. The regular scheme owns the XCTest action; the App Store scheme is build-only.

```sh
NEONOTO_DERIVED_DATA=/tmp/NeoNotoDerivedData

xcodebuild build \
  -project NeoNoto.xcodeproj -scheme NeoNoto \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath "$NEONOTO_DERIVED_DATA"

xcodebuild test \
  -project NeoNoto.xcodeproj -scheme NeoNoto \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath "$NEONOTO_DERIVED_DATA"

xcodebuild build \
  -project NeoNoto.xcodeproj -scheme 'NeoNoto (AppStore)' \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath "$NEONOTO_DERIVED_DATA" \
  CONFIGURATION_BUILD_DIR="$NEONOTO_DERIVED_DATA/AppStoreProducts"
```

- Serialize builds sharing a DerivedData directory. Keep the App Store product directory separate so it does not overwrite the regular dev app.
- Add new source/resource files to the appropriate build phases of **both** app targets in `NeoNoto.xcodeproj/project.pbxproj`; check test-target membership separately.
- When piping build output through `tail` or another filter, enable `pipefail` and retain the complete log outside the repository.
- For document/UI changes, run relevant XCTest coverage and both app builds. Keep fixtures isolated from the user's recent history and open documents.
- Before claiming a visual change is complete, reload the correct built app and inspect its actual UI. Compilation alone does not verify materials, clipping, insets, sidebar layout or document switching.
- Cover multiple independent drafts, row switching, save success/cancel, startup, sidebar/toolbar collapse, narrow layouts, scrolling and themes when those behaviors change.
- Documentation-only changes need file/path and diff checks, not an app rebuild.

## Conventions and distribution

- Match local Swift/Objective-C formatting, including tabs and the surrounding brace style. Preserve existing GPL/copyright headers.
- Keep AppKit/document/view mutations on the main thread. Separate document ownership from the shared window/editor presentation.
- Do not change bundle identifiers, deployment target, dependency versions, entitlements or release configuration unless the task requires it. Do not restore the original author's signing team or iCloud container identifiers.
- CI is defined in `.github/workflows/ci.yml`. `.github/workflows/release.yml` publishes architecture-specific/universal DMGs and the appcast on `v*` tags; a manual dispatch builds artifacts without publishing a release.
- Distribution is currently ad-hoc signed and unnotarized. Do not claim notarization or Developer ID signing without verifying it.
- Custom themes live under `~/Library/Application Support/NeoNoto/Themes/`.
