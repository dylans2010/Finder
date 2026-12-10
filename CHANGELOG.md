# Changelog

## Unreleased

### Commands, tabs and inspection
- Central command registry: menus, toolbar buttons, the context menu and the new
  Command Palette (`Shift+Cmd+P`) run the same commands with the same enabled rules.
- Go menu: Back (`Cmd+[`), Forward (`Cmd+]`), Home, Desktop, Documents, Downloads,
  Applications, Utilities, Computer and Go to Folder (`Shift+Cmd+G`) with `~`,
  relative paths, pasted file URLs and folder completion. `Option+Left/Right`
  still work in the file list.
- Native window tabs: New Tab (`Cmd+T`), Open in New Tab / New Window, Reopen
  Closed Tab (`Shift+Cmd+T`), Close Other Tabs.
- Inspector (`Option+Cmd+I`) and Get Info windows (`Cmd+I`): type, sizes, dates,
  link targets, permissions, image and PDF metadata, on-demand folder totals, and
  SHA-256/SHA-512/SHA-1/MD5 checksums with comparison.
- Quick Look (Space or `Cmd+Y`), Duplicate (`Cmd+D`), Extract Archive (ZIP), Copy as
  Path (`Option+Cmd+C`) in seven formats, Share, Open in Terminal.
- New File from Template: 13 built-in templates plus any files in
  `~/Library/Application Support/Win Finder/Templates`.
- Favorite folders in the sidebar.

### Commands, tabs and inspection
- Central command registry: menus, toolbar buttons, the context menu and the new
  Command Palette (`Shift+Cmd+P`) run the same commands with the same enabled rules.
- Go menu: Back (`Cmd+[`), Forward (`Cmd+]`), Home, Desktop, Documents, Downloads,
  Applications, Utilities, Computer and Go to Folder (`Shift+Cmd+G`) with `~`,
  relative paths, pasted file URLs and folder completion. `Option+Left/Right`
  still work in the file list.
- Native window tabs: New Tab (`Cmd+T`), Open in New Tab / New Window, Reopen
  Closed Tab (`Shift+Cmd+T`), Close Other Tabs.
- Inspector (`Option+Cmd+I`) and Get Info windows (`Cmd+I`): type, sizes, dates,
  link targets, permissions, image and PDF metadata, on-demand folder totals, and
  SHA-256/SHA-512/SHA-1/MD5 checksums with comparison.
- Quick Look (Space or `Cmd+Y`), Duplicate (`Cmd+D`), Extract Archive (ZIP), Copy as
  Path (`Option+Cmd+C`) in seven formats, Share, Open in Terminal.
- New File from Template: 13 built-in templates plus any files in
  `~/Library/Application Support/Win Finder/Templates`.
- Favorite folders in the sidebar.

### Smart folders, Get Info, templates and tabs
- Smart folders (Tools ▸ New Smart Folder…): saved searches by kind, name,
  extension, minimum size, modification date, tag and hidden status, listed in
  the sidebar and shown in place without moving anything. Stored in
  `~/Library/Application Support/Win Finder/SmartFolders.json`.
- Get Info: rename in place, choose the default application for the file's type,
  and a summary window (count, total size including folder contents) when more
  than three items are selected.
- Settings ▸ Templates: import, edit, remove (to the Trash) your own templates.
- Go to Folder accepts file paths (opens the folder and selects the file) and
  offers Grant Access when macOS protects the destination.
- Tabs: Rename Tab…, Move Tab to New Window, Open in Background Tab.
- Recursive search showed no relative path under symlinked folders such as `/tmp`.

### Fixes to unreleased work
- Opening a second window or tab crashed the app: the customizable toolbar
  introduced earlier made AppKit throw while inserting items. The toolbar is no
  longer customizable and Customize Toolbar… is gone.
- The app could hang at launch with no window while a system privacy prompt was
  pending, because permission checks ran on the main thread. They now run in the
  background.
- The file list logged an unsatisfiable-constraint error for every row.

### Views, organizing and settings
- Icon view (`Cmd+2`; list is `Cmd+1`) with Quick Look thumbnails, per window,
  with a default and icon size in Settings ▸ Appearance.
- Optional Kind column and sort; show or hide Date Modified, Size and Kind from
  the column header's context menu.
- Organize Folder…: sorts loose files into subfolders by kind or by month, after
  showing where each file will go. Nothing is overwritten.
- Compare with Folder…: files only in one folder, files that differ, by content.
- Inspector: text preview, access-control entries, permission mode editing with
  confirmation, and Suggest Tags.
- Settings: Appearance (light/dark/system, default view, icon size, path bar and
  status bar visibility) and Intelligence (on/off, model status, large-file size
  for Clean Folder).

### Tools and on-device intelligence
- Rename Items…: replace text, name-and-number, or change case, with a preview
  that flags conflicts; batches that shift or swap names cannot overwrite.
- Clean Folder…: lists duplicates (by SHA-256), empty folders, large files, old
  installers and temporary files for review. Nothing is preselected and items
  go to the Trash only when you choose.
- Finder-compatible Tags…, Make Alias, Make Symbolic Link, Export Directory
  Listing…, Close Tabs to the Right.
- Inspector: tags, audio/video duration, dimensions, frame rate, codecs.
- Inspector ▸ Intelligence (macOS 26+ with Apple Intelligence): Suggest Name and
  Summarize, on device through Foundation Models. A suggestion is validated,
  shown beside the current name, and applied only when you press Rename.

### Permissions
- First-launch guide and a Settings ▸ Permissions pane showing Full Disk Access
  and per-folder status as actually observed, with buttons for System Settings,
  requesting access and relaunching. Status is rechecked when the app becomes active.
- A folder that cannot be read is no longer shown as an empty list. The reason
  (privacy protection, file permissions, missing folder, unresponsive volume) is
  shown with the recovery actions that apply, including Grant Access through the
  system open panel; granted folders are remembered with bookmarks.
- Show Hidden Files (`Shift+Cmd+.`).
- Remove the `com.apple.security.files.all` entitlement, which is not a real
  entitlement and never had an effect. See `docs/permissions.md`.

### Interface
- Compact path bar: left-aligned breadcrumbs with folder icons, no glass capsule.
- File list without alternating stripes; monochrome sidebar symbols; slimmer
  status bar; toolbar reduced to navigation, New, Sort and Actions.
- Rebuild the window on native controls: `NSTableView` file list (native selection,
  sort indicators, resizable columns, type-select, inline rename with `F2`),
  SwiftUI toolbar with overflow, `.searchable` search field, collapsible sidebar
  sections with context menus, native alerts and confirmation dialogs.
- Adopt Liquid Glass on macOS 26 and later through system toolbar, sidebar and
  glass-effect APIs; macOS 14 and 15 use the standard appearance.
- Move extension management into the Settings window (Extensions tab).
- Localize the sidebar, which was hardcoded in Italian, and all new strings.
- Add menu commands and shortcuts: Enclosing Folder (`Cmd+Up`), Edit Path
  (`Cmd+L`), Find (`Cmd+F`), Refresh (`Cmd+R`), Open (`Cmd+O`), Move to Trash
  (`Cmd+Delete`); Return opens the selection.
- Dragging several files to another app now delivers all of them, not only the first.
- Restore each window's folder and sidebar state on relaunch.

### Security
- Extensions must be approved before they can run. Approval is bound to a SHA-256
  of the manifest, so a changed file needs approval again. **Existing extensions
  need a one-time approval in Settings ▸ Extensions.**
- Extension commands that fail now report their exit status and error output.
- Removing an extension moves it to the Trash instead of deleting it.

### Reliability and performance
- Read folders, trash and delete off the main thread; discard results that are no
  longer current.
- Stop listing every ancestor folder each time the path bar is drawn; subfolder
  menus are read when opened.
- Cancel buttons for transfers and ZIP creation.
- Show why a folder cannot be read, and fall back to the nearest existing folder
  when the current one disappears.
- Fix newly created or renamed items not being selected when the folder is reached
  through a symlinked path such as `/tmp`.
- Reject invalid names (empty, `.`, `..`, containing `/`) with an error instead of
  silently ignoring them.

### Maintenance
- Split the 900-line model and 950-line view into feature folders
  (see `docs/architecture.md`); adopt the Swift 6 language mode.
- Replace `print` debugging and `NSError` literals with unified logging and typed errors.
- 77 regression tests (was 17). Remove the unused custom drag type, stray icon
  sources, Xcode user data and template UI tests.
- The window subtitle no longer shows the app version (see About Win Finder).

## 0.3.0 — 2026-09-23 (build 11)

### Compatibility
- Target macOS 14 Sonoma instead of macOS 26. Observation APIs require macOS 14;
  macOS 13 is not supported. Fixes the source/build mismatch in [issue #2](https://github.com/Skimmenthal13/winfinder/issues/2).
- Verify both Apple Silicon and Intel slices, including embedded Sparkle helpers.
- Correct the feed metadata for the existing v0.2.0 and v0.1.8 downloads; historical
  DMGs remain unchanged and still require macOS 26.

### File operations
- Run copying and moving in the background, with per-item progress and a summary
  of errors. Completed copies are published from temporary staging folders.
- Share cut/paste state across windows and preserve failed moves for retry.
- Keep keyboard actions scoped to the active window; fix Delete event consumption.
- Report creation, rename and deletion failures instead of silently ignoring them.
- Create ZIP archives asynchronously, preserve nested paths and existing archives,
  and avoid publishing incomplete archives on compression failure.
- Pass extension file paths as shell arguments, accepting bare `{file}` and the
  documented standalone quoted placeholders.

### Navigation and search
- Add back/forward history and Option+Left/Right shortcuts.
- Add F2 rename, new file/folder shortcuts and the keyboard shortcuts panel.
- Preserve sorting across refresh and search, with folders first.
- Clear stale selections after deletion or navigation.
- Refresh active searches after filesystem changes, debounce and cancel obsolete
  searches, and display a notice when more than 500 results match.

### Maintenance
- Add a shared Xcode scheme, 17 regression tests, a universal-build compatibility
  checker and a GitHub Actions workflow.
- Keep app version and build number in Xcode build settings as the single source
  used by the generated Info.plist.

### Validation limits
- Local tests run on the available Mac. Runtime testing on macOS 14/15 is pending.
- GitHub Actions passed for the prerelease commit. Developer ID signing and Apple
  notarization are complete for the app and DMG, with stapled tickets and
  successful Gatekeeper checks.
- Promoted the existing signed build to stable without waiting for reporter
  feedback; confirmation from the issue reporter remains pending.
