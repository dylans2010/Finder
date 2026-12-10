# Filesystem access and permissions

## Configuration

| Setting | Value | Why |
|---|---|---|
| App Sandbox | Off | A general file manager must reach arbitrary folders and volumes and run user extensions; the sandbox allows neither. Win Finder is distributed directly (Developer ID), not through the Mac App Store. |
| Hardened Runtime | On | Required for notarization; no runtime exceptions are requested. |
| Entitlements | None | No entitlement grants access to protected folders. The file previously carried `com.apple.security.files.all`, which is not a real entitlement and had no effect; it was removed. |

Access to protected locations is decided by the user through macOS privacy
controls (TCC). Win Finder never bypasses them: it only attempts ordinary file
operations and reacts to the answer.

## What macOS protects

- **Desktop, Documents, Downloads, removable volumes, network volumes** — macOS
  asks once per category the first time the app touches them
  (*Files and Folders*). A refusal can be changed only in System Settings.
- **Mail, Messages, Safari data, other apps' containers, Time Machine backups** —
  readable only with *Full Disk Access*, which is never prompted for; the user
  adds the app in System Settings and relaunches it.

Full Disk Access is optional. Without it everything outside those locations
works, and the per-folder prompts cover the common folders.

## How Win Finder handles it

- **First launch** shows a sheet (`PermissionsOnboardingView`) explaining the
  above. Nothing is requested until the user presses a button.
- **Settings ▸ Permissions** (`PermissionsSettingsView`) shows the current state
  and offers Request Access, Open System Settings and Relaunch.
- **Status is observed, not guessed.** macOS has no API to query these
  permissions, so `PermissionsStore` derives status from real access attempts:
  - Full Disk Access: listing locations that only it unlocks. Readable means
    allowed, "Operation not permitted" means not allowed, and if neither can be
    observed the pane says the status can't be determined.
  - Desktop/Documents/Downloads: "Not Requested" until the user presses Request
    Access or browses there, because the first attempt is what makes macOS ask.
- **Rechecking** happens each time the app becomes active (returning from System
  Settings). A window showing an inaccessible folder reloads at the same moment.
- **An unreadable folder is never shown as empty.** The file list is replaced by
  an explanation with the actions that can help for that specific failure
  (`FolderLoadFailure`): privacy refusal (`EPERM`), file permissions (`EACCES`),
  missing folder, unresponsive volume, or other error.
- **Grant Access** opens the system open panel. Choosing a folder there is the
  user's consent; Win Finder stores a bookmark (`FolderAccessStore`) and
  re-activates it at launch. Saved folders are listed, and removable, in
  Settings ▸ Permissions. Outside the sandbox macOS does not guarantee that a
  bookmark alone restores a privacy grant after relaunch; if it does not, the
  folder reports the refusal again and the same choices are offered.
- **Hidden files** are shown with View ▸ Show Hidden Files (`Shift-Cmd-.`).

## Running an unsigned development build

Privacy grants are tied to the app's code signature. A build made with
`CODE_SIGNING_ALLOWED=NO` has no stable identity, so macOS may refuse protected
folders without ever asking. That, not an entitlement problem, is why such a
build could not open Downloads. To exercise the permission flows locally, sign
the build ad hoc:

```sh
xcodebuild -project winfinder.xcodeproj -scheme winfinder -configuration Release \
  -derivedDataPath /tmp/winfinder-signed \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build
# Ad hoc signatures carry no team, so the Hardened Runtime would reject the
# embedded Sparkle framework; re-sign without the runtime flag for local use only.
codesign --force --deep -s - '/tmp/winfinder-signed/Build/Products/Release/Win Finder.app'
```

Each rebuild changes the ad hoc identity, so macOS asks again. Release builds are
signed with Developer ID and keep their grants across updates.
