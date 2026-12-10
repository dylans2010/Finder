# Win Finder

A file manager for macOS that feels like home — for anyone who comes from Windows.

🇬🇧 English &nbsp; [🇮🇹 Italiano](README.it.md) &nbsp; [🇩🇪 Deutsch](README.de.md) &nbsp; [🇪🇸 Español](README.es.md) &nbsp; [🇨🇳 中文](README.zh.md) &nbsp; [🇲🇬 Malagasy ❤️](README.mg.md)

![Win Finder screenshot](docs/screenshot.png)

## What's new in 0.3.0

- **Fixed [issue #2](https://github.com/Skimmenthal13/winfinder/issues/2)** — corrected the mismatch between the documented macOS requirement and the released app. Version 0.3.0 targets macOS 14 Sonoma and later on Apple Silicon and Intel; macOS 13 is not supported.
- **More responsive file transfers** — copying and moving run in the background, with per-item progress and an error summary. Incomplete copies are not exposed as finished files.
- **Reliable file operations** — cut/paste works across windows and failed moves can be retried. Keyboard commands affect only the active window; creation, rename and deletion failures are reported.
- **Background ZIP creation** — preserves nested paths and existing archives, and avoids leaving incomplete archives when compression fails.
- **Navigation and shortcuts** — back/forward history with `Option+Left/Right`, `F2` to rename, shortcuts for new files and folders, and a keyboard shortcuts panel.
- **Search and sorting** — active searches refresh when files change, obsolete searches are cancelled, and a notice appears above 500 matches. Sorting survives refreshes and searches, with folders first; stale selections are cleared after navigation or deletion.
- **Extensions and quality checks** — improved handling of file paths in extension commands, 17 regression tests and automated universal-build compatibility checks.

[Download 0.3.0 and read the release notes](https://github.com/Skimmenthal13/winfinder/releases/tag/v0.3.0). The app and DMG are Developer ID signed and Apple-notarized. The minimum OS and both architectures have been checked; direct runtime testing on macOS 14/15 and confirmation from the issue reporter are still pending.

## Why Win Finder?

macOS is a great operating system. But if you spent years on Windows, the Finder feels wrong in ways that are hard to explain: no editable path bar, no inline search, no right-click "New File", Delete doesn't delete. Small things that add up to constant friction.

Win Finder fixes that. It's a native macOS file manager built around the workflows that Windows users already know.

## Features

- **Editable path bar** — always visible above the file list. Click it (or press `Cmd+L`), type a path, press Enter. Works like Windows Explorer; a path that doesn't exist keeps the field open so you can fix it.
- **Breadcrumb navigation** — the path bar shows each folder as a clickable token. Click any segment to navigate there. Click the `>` separator to see subfolders at that level. Click empty space in the bar to switch to editable text mode.
- **Inline search** — native search field in the toolbar (`Cmd+F`). Searches recursively through all subfolders by default. Supports wildcards (`*.pdf`, `doc*`). Results show the relative path so you always know where a file lives.
- **Sidebar** — Favorites (Desktop, Documents, Downloads, Pictures), Locations, Devices, and Recent paths — saved across sessions.
- **Windows Explorer-style list** — Name, Date Modified, Size columns with clickable, resizable headers for sorting. Folders always on top. `F2` renames in place.
- **Colorful file icons** — 404 file type icons from the [file-icon-vectors](https://github.com/dmhendricks/file-icon-vectors) Vivid set. PDF files are red, ZIPs are purple, Swift files are orange — just like you'd expect on Windows.
- **Right-click context menu** — Open, Open With, Copy, Cut, Paste, Rename, Compress to ZIP, New Folder, New File, AirDrop, Move to Trash (hold `Option` for Delete Permanently).
- **Keyboard shortcuts** — `Delete` moves to Trash, `Shift+Delete` permanently deletes with confirmation, `Cmd+C` / `Cmd+V` copy and paste files.
- **Type-to-select** — press a letter to jump to the first file starting with that letter. Press again to cycle through matches.
- **Drag and drop** — between Win Finder windows, onto folders and sidebar items, and to and from other apps. `Cmd` or `Option` held while dropping copies instead of moving.
- **Multi-selection** — `Shift+click` for range selection, `Cmd+click` to toggle individual items.
- **AirDrop** from right-click — share any file directly without opening Finder.
- **Tabs, Go menu and Command Palette** — native window tabs (`Cmd+T`), a Go menu with Go to Folder (`Shift+Cmd+G`), and a palette of every command (`Shift+Cmd+P`).
- **Inspector and Get Info** — metadata, permissions, folder totals and checksums (`Option+Cmd+I`, `Cmd+I`); Quick Look with Space.
- **Templates and favorites** — New File from Template (built-in and your own), favorite folders in the sidebar, customizable toolbar.
- **Tabs, Go menu and Command Palette** — native window tabs (`Cmd+T`), a Go menu with Go to Folder (`Shift+Cmd+G`), and a palette of every command (`Shift+Cmd+P`).
- **Inspector and Get Info** — metadata, permissions, folder totals and checksums (`Option+Cmd+I`, `Cmd+I`); Quick Look with Space.
- **Templates and favorites** — New File from Template (built-in and your own), favorite folders in the sidebar, customizable toolbar.
- **Permissions you control** — a first-launch guide and **Settings → Permissions** explain what macOS protects and show what Win Finder can currently read. A folder it can't open says why and offers Grant Access or System Settings instead of looking empty. Details in [docs/permissions.md](docs/permissions.md).
- **Hidden files** — toggle with `Shift+Cmd+.`.
- **Real-time file system monitoring** — the list updates automatically when files change on disk.
- **Extension system** — add custom actions to the right-click menu via JSON files. Supports nested submenus, separators, custom icons, and context filtering. Manage everything from **Settings → Extensions** (`Cmd+Shift+E`).
- **Multilanguage** — available in English 🇬🇧, Italian 🇮🇹, German 🇩🇪, Spanish 🇪🇸, Simplified Chinese 🇨🇳, and Malagasy 🇲🇬 ❤️. The interface language follows the system language automatically.

## Extension system

Any app can integrate with Win Finder by creating a folder in `~/.config/winfinder/actions/` with an `action.json` file and an optional `icon.png`:

```
~/.config/winfinder/actions/
  my-app/
    action.json
    icon.png        ← loaded automatically if icon field is omitted in JSON
```

```json
{
  "name": "Git",
  "extensions": ["*"],
  "context": ["folder", "background"],
  "submenu": [
    { "name": "Pull", "command": "cd '{file}' && git pull" },
    { "name": "Push", "command": "cd '{file}' && git push" },
    { "separator": true },
    {
      "name": "Branch",
      "submenu": [
        { "name": "Pull from main", "command": "cd '{file}' && git pull origin main" },
        { "name": "Pull from develop", "command": "cd '{file}' && git pull origin develop" }
      ]
    }
  ]
}
```

**Fields:**
- `name` — label shown in the menu
- `extensions` — file extensions to match, or `["*"]` for all files
- `context` — where the action appears: `"file"`, `"folder"`, `"background"` (default: `["file", "folder"]`)
- `command` — shell command to run. `{file}` stands for the selected file path; write it bare or as a standalone `'{file}'` / `"{file}"`. The path is passed as an argument, never pasted into the command text.
- `submenu` — array of nested items (mutually exclusive with `command`)
- `icon` — optional path to a PNG icon file (if omitted, `icon.png` in the same folder is used automatically)
- `separator` — set to `true` for a menu divider

Win Finder watches this folder and lists what it finds in **Settings → Extensions** — no API, no SDK. Because an extension runs shell commands with your permissions, a new or modified extension does nothing until you review its commands there and choose **Trust**. Extensions you create in the built-in editor are trusted when you save them. The same pane enables, disables, edits and removes extensions.

> Upgrading from 0.3.0 or earlier: existing extensions stay in place but need this one-time approval before they appear in menus again.

## Installation

### Requirements
- macOS 14 Sonoma or later
- Apple Silicon or Intel Mac

> Version 0.3.0 requires macOS 14+. The older v0.2.0 and v0.1.8 DMGs remain unchanged and require macOS 26.

### Build from source

```bash
git clone https://github.com/Skimmenthal13/winfinder.git
cd winfinder
open winfinder.xcodeproj
```

Then press `Cmd+R` in Xcode to build and run. Building requires Xcode 26 or later; the app runs on macOS 14 or later, with Liquid Glass on macOS 26 and later.

Command-line build and tests are described in [docs/testing.md](docs/testing.md); the code layout, threading model, storage locations and extension security model are in [docs/architecture.md](docs/architecture.md).

## Roadmap

- [ ] `Option+Tab` to cycle between Win Finder windows
- [ ] Icon view and thumbnail preview
- [ ] Keyboard shortcut customization
- [ ] Community extension library — a separate repo with ready-made JSON actions for popular apps (VS Code, iTerm2, Git, FFmpeg...)
- [ ] **"Open with Win Finder"** in Finder's right-click menu — Finder Sync Extension that adds "Open with Win Finder" to the Finder context menu and registers Win Finder as a handler for `public.folder`
- [ ] **WinFinderPicker** — allow third-party developers to use Win Finder as an alternative file picker in their own apps. Two approaches under evaluation: a **Swift Package (SPM)** that developers import directly, or an **XPC Service** that Win Finder exposes as a system service invoked via IPC. The best approach will be chosen based on architecture and developer experience.

## Contributing

Win Finder is open source and welcomes contributions. If you switched from Windows and something feels off, open an issue — that's exactly the kind of feedback that improves this project.

1. Fork the repo
2. Create a branch (`git checkout -b feature/your-feature`)
3. Commit your changes
4. Open a pull request

## Credits

File type icons from [file-icon-vectors](https://github.com/dmhendricks/file-icon-vectors) by [@dmhendricks](https://github.com/dmhendricks) — a fantastic collection of 400+ SVG file type icons, licensed CC BY-SA 4.0. Thank you for making this available to the community.

## License

MIT — do whatever you want with it.

---

Built by [@Skimmenthal13](https://github.com/Skimmenthal13) — a Windows refugee who got tired of fighting the Finder.

## Legal
- [Privacy Policy](https://skimmenthal13.github.io/winfinder/privacy-policy.html)
- [Terms of Service](https://skimmenthal13.github.io/winfinder/terms-of-service.html)
