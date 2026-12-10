# Architecture

Win Finder is a single-target macOS app (SwiftUI + AppKit, Swift 6 language mode,
main-actor isolation by default). Its only third-party dependency is
[Sparkle](https://github.com/sparkle-project/Sparkle) for updates. The deployment
target is macOS 14; Liquid Glass is used on macOS 26 and later behind availability
checks, with the standard control appearance as the fallback.

## Layout

```
winfinder/
├── App/            App entry point, app delegate, menu commands, window routing
├── Core/           No UI (Commands excepted). Usable and tested without a window.
│   ├── Commands/        CommandRegistry: every menu/toolbar/palette command, defined once
│   ├── Metadata/        File details, folder statistics, checksums, tags
│   ├── SmartFolders/    Saved-search rules and their store
│   ├── Intelligence/    On-device suggestions (Foundation Models), validated before use
│   ├── FileSystem/      Directory listing, FSEvents watching, volumes, name collisions
│   ├── FileOperations/  Copy/move worker, ZIP creation, cut/copy clipboard state, errors
│   ├── Navigation/      Back/forward history
│   ├── Search/          Query patterns and recursive search
│   ├── Persistence/     UserDefaults keys, recent folders
│   ├── Security/        Load-failure classification, permission status, folder bookmarks
│   └── Logging/         Unified-logging categories
├── Models/         FileItem, FileSort
├── Features/       One folder per piece of UI, with the state it owns
│   ├── FileBrowser/     Window root, per-window model and session, NSTableView list
│   ├── Sidebar/  Toolbar/  PathBar/  Settings/  KeyboardShortcuts/
│   ├── Inspector/  GoToFolder/  CommandPalette/  Tools/  SmartFolders/
│   ├── Inspector/  GoToFolder/  CommandPalette/  Tools/  SmartFolders/
│   ├── Permissions/     Onboarding sheet and Settings pane
│   ├── Extensions/      Manifest format, store and trust, runner, settings UI
│   └── Minesweeper/     Easter egg
├── Components/     Shared view helpers (glass styles, drop policy, window reader)
└── Resources/      Asset catalog (app icon, file-type icons), localizations
```

The Xcode project uses file-system-synchronized groups: a file added under
`winfinder/` joins the app target automatically.

## State ownership

| State | Owner | Lifetime |
|---|---|---|
| Recents, mounted volumes, extensions, permissions, folder bookmarks, window router | `AppServices` (owned by `AppDelegate`) | App |
| Cut/copy bookkeeping | `FileClipboard.shared` | App (mirrors the system pasteboard) |
| Folder contents, search, selection, running operations | `FileExplorerModel` | Window |
| Dialog, inline-rename and path-editing requests | `BrowserSession` | Window |

Each window creates its own `BrowserSession`. Menu-bar commands reach the
frontmost one through `@FocusedValue`, so a command can never act on a background
window. External requests (the `winfinder://` URL scheme, the Services menu,
folder-open events) go through `WindowRouter`, which holds a request until a
window exists.

## Commands

`CommandRegistry` holds every command once: identifier, title, symbol, shortcut,
an enabled rule and an action, both taking the window's `BrowserSession`. The menu
bar (`CommandMenuItems`), toolbar buttons, the context menu (`NSMenuItem.command`)
and the Command Palette render from it and run through `CommandRegistry.run`,
which refuses disabled commands. A test fails if two commands share a shortcut.

Tabs are native window tabs: each tab is a browser window with its own session,
so history, selection, sort and search are per tab and inactive tabs do no work
beyond watching their folder.

## Commands

`CommandRegistry` holds every command once: identifier, title, symbol, shortcut,
an enabled rule and an action, both taking the window's `BrowserSession`. The menu
bar (`CommandMenuItems`), toolbar buttons, the context menu (`NSMenuItem.command`)
and the Command Palette render from it and run through `CommandRegistry.run`,
which refuses disabled commands. A test fails if two commands share a shortcut.

Tabs are native window tabs: each tab is a browser window with its own session,
so history, selection, sort and search are per tab and inactive tabs do no work
beyond watching their folder.

## Threading

Views and models run on the main actor. Blocking work does not:

- Directory listing and recursive search are `@concurrent` functions. Each load
  carries a generation number and each search runs in a cancellable task, so a
  result that is no longer current is dropped instead of overwriting newer state.
- Copies and moves run on one serial queue shared by all windows, so two
  transfers never race for the same destination name.
- ZIP creation and extension commands are child processes awaited asynchronously.

Folder changes arrive through FSEvents (`DirectoryWatcher`); nothing polls.

## File list and icon view

Each window shows its folder as a list or as icons (`BrowserViewMode`, stored per
window). The icon view (`FileIconGridView`) is a lazy SwiftUI grid: only visible
cells exist, and each loads a Quick Look thumbnail into a bounded cache. Its
context menu is the same AppKit menu as the list's, shown through
`RightClickCatcher`.

The column view (`ColumnBrowserView`) keeps a `ColumnTrail` of selections and
lists each column's folder off the main actor, watching it with FSEvents. The
window's model follows the focused column, so commands, the path bar and the
status bar act on what has focus. The gallery view shows a large Quick Look
thumbnail of the selection above a strip of the folder's items. Views drawn in
SwiftUI take keyboard focus and drive Quick Look through `FileKeyResponder`, an
invisible AppKit responder.

The split view (View ▸ Show Split View) adds a second pane with its own
`BrowserSession` and model. Clicking into one pane clears the other pane's
selection, so menu commands never act on the pane the user is not working in;
Copy/Move to Other Pane act on the pane clicked last.


The list is an `NSTableView` wrapped in `FileTableView`, not SwiftUI's `Table`:
it gives row reuse for large folders, native type-select, inline editing,
multi-row drag and drop and an `NSMenu` context menu on macOS 14.
`FileTableCoordinator` observes the model with `withObservationTracking` and
applies only what changed.

## File-operation guarantees

- Nothing is overwritten. Copies, moves, new items and archives take a free name
  (`name 1.ext`), and renaming onto an existing item fails with an error.
- Copies and archives are built in a hidden staging folder in the destination and
  moved into place when complete, so a failure or cancellation leaves no partial
  output.
- A folder cannot be moved or copied into itself, including through symlinks.
- Failures are collected per item and shown; they are also logged.
- When a paste or drop meets names already taken, a sheet offers Keep Both (the
  default), Replace or Skip per item. Replace moves the existing item to the Trash
  first, and only after a copy is complete; nothing is deleted outright.
- Transfers started while one runs are queued per window and run in order.
- Renames, moves, copies, new items, Organize, Sync Folder and Move to Trash are
  recorded in `OperationHistory` (app-wide) for Edit ▸ Undo/Redo. Undo checks the
  filesystem first (the item is still where it was, the old location is free) and
  reports instead of overwriting; undoing a created item moves it to the Trash.
  Delete Immediately is logged but cannot be undone. While a text field is being
  edited, Undo and Redo go to the text instead.

## Persistent data

| Data | Location |
|---|---|
| Preferences, recent folders, trusted-extension fingerprints, folder bookmarks, column layout | `UserDefaults` (`com.skimmenthal.winfinder`), keys in `PreferenceKey` |
| Current folder and sidebar visibility per window | Scene storage (system window restoration) |
| Extensions | `~/.config/winfinder/actions/` |
| Smart folders | `~/Library/Application Support/Win Finder/SmartFolders.json` |
| User file templates | `~/Library/Application Support/Win Finder/Templates/` |
| Intelligence history | `~/Library/Application Support/Win Finder/IntelligenceHistory.json` |
| File operation log (last 500) | `~/Library/Application Support/Win Finder/OperationHistory.json` |
| Smart folders | `~/Library/Application Support/Win Finder/SmartFolders.json` |
| User file templates | `~/Library/Application Support/Win Finder/Templates/` |
| Folder customizations (display name, symbol, color, defaults; bookmark + last path) | `~/Library/Application Support/Win Finder/FolderCustomizations.json` |

## Permissions

See [permissions.md](permissions.md) for the sandbox and entitlement decisions and the access-recovery flow.

## Extensions and trust

An extension is a JSON manifest that adds shell commands to the context menu (see
the README for the format). Because a manifest is executable code:

- Discovering a manifest never makes it runnable. It appears in
  **Settings ▸ Extensions** as needing approval, where its commands can be reviewed.
- Approval stores a SHA-256 of the manifest. If the file changes, approval is
  required again. Extensions written in the in-app editor are approved on save.
- The selected file path is passed to `/bin/sh` as the positional argument `$1`;
  `{file}` placeholders are rewritten to `"$1"`. A filename is never parsed as
  shell syntax.
- A command that cannot start or exits non-zero is reported with its error output.

## On-device intelligence

`FileIntelligence` (Foundation Models, macOS 26+, only when the system reports
the model available) offers Suggest Name and Summarize for one file. Model
inference is separated from filesystem execution:

- The model gets a bounded excerpt (first 3,000 characters, first three PDF
  pages, or Vision image labels) and no tools. It cannot run anything.
- Excerpts are passed as delimited, untrusted data. If a document's text steers
  the model anyway, the output is still only a string.
- A suggested name is reduced to one valid path component with the original
  extension (`sanitizedFileName`), shown beside the current name, and applied
  through the normal rename path only when the user presses Rename.
- Nothing is sent off the Mac, and nothing runs until the user asks.

Further model features follow the same rules:

- Find with Natural Language: the model fills a fixed `@Generable` schema of
  smart-folder rules (`NaturalLanguageSearch`); every field is validated and
  clamped, shown for editing, and results come only from the filesystem search.
- Suggest Names (2–20 files) plans renames with `BatchRename`'s conflict rules
  and applies only checked rows through `BatchRename.apply`.
- Describe Folder computes `FolderReport` statistics without reading contents;
  the model writes a description from those statistics and names only.
- Applied suggestions are logged to `IntelligenceHistory` (last 200 entries).

Clean Folder does not use the model: `FolderAnalysis` finds candidates with
deterministic checks and never deletes.

## Logging

`Log` defines `Logger` categories (`lifecycle`, `filesystem`, `file-operations`,
`search`, `extensions`, `persistence`) under the bundle identifier. File paths are
logged as private. View them with:

```sh
log stream --predicate 'subsystem == "com.skimmenthal.winfinder"'
```
