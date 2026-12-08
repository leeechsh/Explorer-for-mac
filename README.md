<div align="center">

**English** · [简体中文](README.zh-CN.md)

<img src="docs/images/icon.png" width="128" alt="Explorer for Mac icon">

# Explorer for Mac

**The Windows 11 File Explorer you already know, rebuilt natively for macOS.**

Enter opens. F2 renames. Cut and paste just works. Type a path into the address bar.

[![Latest release](https://img.shields.io/github/v/release/leeechsh/Explorer-for-mac?label=release&color=2f6fde)](https://github.com/leeechsh/Explorer-for-mac/releases/latest)
[![Build](https://img.shields.io/github/actions/workflow/status/leeechsh/Explorer-for-mac/release.yml?label=build)](https://github.com/leeechsh/Explorer-for-mac/actions/workflows/release.yml)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple)](#requirements)
[![Apple silicon and Intel](https://img.shields.io/badge/arm64%20%7C%20x86__64-supported-555)](#installation)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[**Download**](https://github.com/leeechsh/Explorer-for-mac/releases/latest) ·
[Features](#features) ·
[Installation](#installation) ·
[Shortcuts](#keyboard-shortcuts) ·
[Build from source](#build-from-source)

<br>

<img src="docs/images/details-light.png" width="820" alt="Explorer for Mac showing a folder in Details view">

</div>

## Why Explorer for Mac?

Switching from Windows means relearning how to manage files.
Finder renames when you press Return, has no real cut and paste, ignores Backspace and hides the path.

Explorer for Mac keeps your Windows habits in a native Mac app.
It is written in Swift with AppKit, starts instantly, and follows your system theme and language.

| You want to… | Explorer for Mac | Finder |
|---|---|---|
| Open the selected item | <kbd>Enter</kbd> | <kbd>⌘</kbd> <kbd>↓</kbd> (Return renames) |
| Rename | <kbd>F2</kbd> | <kbd>Return</kbd> |
| Cut and paste | <kbd>⌘</kbd> <kbd>X</kbd>, then <kbd>⌘</kbd> <kbd>V</kbd> | Copy, then <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>V</kbd> only |
| Go back | <kbd>Backspace</kbd> | <kbd>⌘</kbd> <kbd>[</kbd> |
| Type a path | <kbd>⌘</kbd> <kbd>L</kbd>, <kbd>⌥</kbd> <kbd>D</kbd> or <kbd>F4</kbd>, right in the address bar | A separate Go to Folder dialog |
| See folders first | Always, with natural number sorting | Needs a setting |
| Create a text file | New ▸ Text Document | Not available |
| Copy a file's path | Right-click ▸ Copy as path | Hold <kbd>⌥</kbd> and right-click |
| Copy a folder over another | Merges the contents, as on Windows | Replaces the whole folder |

> [!TIP]
> Most <kbd>Ctrl</kbd> shortcuts from Windows work too. <kbd>Ctrl</kbd> <kbd>C</kbd> copies and <kbd>Ctrl</kbd> <kbd>V</kbd> pastes, even with a non-Latin input source.

## Features

### Navigation
- **Breadcrumb address bar.** Click a part of the path to jump there, or the `›` next to it to pick a subfolder. Type any path, including `~`, Windows-style backslashes and `%USERPROFILE%`.
- **Tabs and windows.** Open folders in new tabs, drag to reorder (or use **Move Tab Left/Right** in the Window menu), switch with <kbd>Ctrl</kbd> <kbd>Tab</kbd>. Open more windows from the menu or the Dock.
- **Navigation pane** with Home, Quick access, and Locations: This Mac with its drives, cloud drives and Trash.
- **Quick access.** Pin a folder by dragging it in or from the right-click menu, and drag pinned folders to reorder them.
- **This Mac view.** Standard folders and every drive with its free space, like This PC on Windows. External and network drives can be ejected from the pane.

### Files
- **Cut, copy and paste** between folders, tabs and windows. Cut items stay dimmed until pasted.
- **Undo and redo** for moves, copies, renames, new items and trash.
- **Conflict dialog** to replace, skip or keep both, with an option to apply to all.
- **Progress window** with speed, time left and Cancel. Cancelling rolls back what was copied.
- **New folder and new text document** in one click, ready to rename.
- **ZIP.** Compress to ZIP and Extract All. Non-English file names are marked as UTF-8.
- **Search** the current folder and below, with wildcards like `*.pdf`.

### Cloud drives
- iCloud Drive, OneDrive, Google Drive, Dropbox and other File Provider drives appear under Locations.
- A **Status** column shows whether each item is online-only, on this Mac, syncing or in error, as in Windows.
- Right-click to **Download** an item or **Free Up Space** on this Mac.

### Views
- **Details, List, Medium icons and Large icons**, switchable with <kbd>⌘</kbd> <kbd>1</kbd> to <kbd>⌘</kbd> <kbd>4</kbd>.
- **Sort** by name, date modified, type, size or date created. Folders always come first.
- Sizes in readable units: `512 B`, `12.3 MB`, `1.24 GB`.
- **Preview pane** for images, text and anything Quick Look can show.
- **Properties window** with size, contents, dates and location.
- Toggles for **hidden items** and **file name extensions**.

### A real Mac app
- Light, dark or system theme.
- English, Korean, Japanese, Simplified Chinese, Spanish, German and French, following your system language.
- Separate native builds for Apple silicon and Intel.
- Light on memory: tabs you are not looking at release their memory and come back as you left them.
- Updates itself: when a new release is out, Explorer downloads the build for your Mac, checks its checksum and relaunches. No telemetry, no account.

## Screenshots

<table>
  <tr>
    <td width="50%"><img src="docs/images/this-mac.png" alt="This Mac view with folders and drives"></td>
    <td width="50%"><img src="docs/images/icons-dark.png" alt="Large icons view in dark mode with two tabs"></td>
  </tr>
  <tr>
    <td align="center"><b>This Mac</b> with standard folders and drive usage</td>
    <td align="center"><b>Large icons</b> and tabs in dark mode</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/cut-paste.png" alt="Three files cut and dimmed until pasted"></td>
    <td width="50%"><img src="docs/images/type-a-path.png" alt="Typing a path into the address bar"></td>
  </tr>
  <tr>
    <td align="center"><b>Cut and paste</b>: cut items stay dimmed</td>
    <td align="center"><b>Type a path</b> right in the address bar</td>
  </tr>
</table>

## Installation

1. Open the [latest release](https://github.com/leeechsh/Explorer-for-mac/releases/latest) and download the file for your Mac:

   | Your Mac | Download |
   |---|---|
   | Apple silicon (M1 or later) | `Explorer-x.y.z-arm64.dmg` |
   | Intel | `Explorer-x.y.z-x86_64.dmg` |

   A `.zip` of the same app is next to each DMG if you prefer it.

   Not sure? Choose **Apple menu ▸ About This Mac**. "Chip: Apple M…" means Apple silicon, "Processor: Intel…" means Intel.
2. Open the DMG and drag **Explorer.app** onto the **Applications** shortcut.
3. Open Explorer from Applications.

Later versions install themselves: Explorer offers **Install and Relaunch** when a new release is out.

### First launch

Release builds are not notarized by Apple, so macOS blocks them the first time with a message that it cannot verify the app.
Allow it once in either of these ways:

- Open **System Settings ▸ Privacy & Security**, scroll down and click **Open Anyway** next to Explorer.
- Or run this in Terminal:

  ```sh
  xattr -dr com.apple.quarantine /Applications/Explorer.app
  ```

After that it opens normally. Each release lists SHA-256 checksums for its files so you can check the download.

### Requirements

- macOS 14 Sonoma or later
- Apple silicon or Intel Mac

### Permissions

macOS may ask for access the first time you open folders such as Desktop, Documents or Downloads.
Click **Allow** so Explorer can list them.
To browse everything without prompts, including the Trash, turn Explorer on in **System Settings ▸ Privacy & Security ▸ Full Disk Access**.

## Keyboard shortcuts

<details open>
<summary><b>Navigation</b></summary>

| Action | Shortcut |
|---|---|
| Open | <kbd>Enter</kbd> or <kbd>⌘</kbd> <kbd>↓</kbd> |
| Back / Forward | <kbd>Backspace</kbd> or <kbd>⌘</kbd> <kbd>[</kbd> / <kbd>⌘</kbd> <kbd>]</kbd> |
| Up one level | <kbd>⌥</kbd> <kbd>↑</kbd> or <kbd>⌘</kbd> <kbd>↑</kbd> |
| Edit the address | <kbd>⌘</kbd> <kbd>L</kbd>, <kbd>⌥</kbd> <kbd>D</kbd>, <kbd>F4</kbd> or <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>G</kbd> |
| Search | <kbd>⌘</kbd> <kbd>F</kbd>, <kbd>F3</kbd> or <kbd>Ctrl</kbd> <kbd>E</kbd> |
| Refresh | <kbd>⌘</kbd> <kbd>R</kbd> or <kbd>F5</kbd> |
| This Mac / Home | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>C</kbd> / <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>H</kbd> |
| Applications | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>A</kbd> |

</details>

<details>
<summary><b>Files</b></summary>

| Action | Shortcut |
|---|---|
| Rename | <kbd>F2</kbd> |
| Cut / Copy / Paste | <kbd>⌘</kbd> <kbd>X</kbd> / <kbd>⌘</kbd> <kbd>C</kbd> / <kbd>⌘</kbd> <kbd>V</kbd> |
| Move here | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>V</kbd> |
| Copy as path | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>C</kbd> |
| Duplicate | <kbd>⌘</kbd> <kbd>D</kbd> |
| Move to Trash | <kbd>Delete</kbd>, <kbd>⌘</kbd> <kbd>Backspace</kbd> or <kbd>Ctrl</kbd> <kbd>D</kbd> |
| Delete permanently | <kbd>⇧</kbd> <kbd>Delete</kbd> or <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>Backspace</kbd> |
| New folder | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>N</kbd> |
| Undo / Redo | <kbd>⌘</kbd> <kbd>Z</kbd> / <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>Z</kbd> or <kbd>Ctrl</kbd> <kbd>Y</kbd> |
| Properties | <kbd>⌘</kbd> <kbd>I</kbd> |
| Select all | <kbd>⌘</kbd> <kbd>A</kbd> |

`Delete` here means the forward delete key, <kbd>Fn</kbd> <kbd>Backspace</kbd> on a MacBook.

</details>

<details>
<summary><b>Windows, tabs and views</b></summary>

| Action | Shortcut |
|---|---|
| New window / New tab | <kbd>⌘</kbd> <kbd>N</kbd> / <kbd>⌘</kbd> <kbd>T</kbd> |
| Close tab | <kbd>⌘</kbd> <kbd>W</kbd> |
| Next / Previous tab | <kbd>Ctrl</kbd> <kbd>Tab</kbd> / <kbd>Ctrl</kbd> <kbd>⇧</kbd> <kbd>Tab</kbd> |
| Details / List / Medium / Large icons | <kbd>⌘</kbd> <kbd>1</kbd> to <kbd>⌘</kbd> <kbd>4</kbd> |
| Preview pane | <kbd>⌥</kbd> <kbd>P</kbd> |
| Show hidden items | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>.</kbd> |

</details>

## FAQ

<details>
<summary><b>Does it replace Finder?</b></summary>

No. Finder keeps running because macOS uses it for the desktop.
Explorer is a separate app you use instead of Finder windows.
Choose **Show in Finder** in the right-click menu whenever you need Finder.
</details>

<details>
<summary><b>Can other apps' "Show in Finder" open Explorer?</b></summary>

Yes, in most apps. Run this in Terminal, then quit and reopen the apps you use:

```sh
defaults write -g NSFileViewer -string com.vp.explorer
```

Explorer opens the item's folder in a new tab and selects it.
This is a hidden macOS setting. Apps that ask Finder directly still open Finder,
and Explorer's own **Show in Finder** always goes to Finder.
To undo it:

```sh
defaults delete -g NSFileViewer
```
</details>

<details>
<summary><b>Can I open a folder in Explorer from Terminal?</b></summary>

Yes.

```sh
open -a Explorer ~/Projects
```
</details>

<details>
<summary><b>Why is there a separate download for Apple silicon and Intel?</b></summary>

Each file contains only the code your Mac runs, so the download is about half the size of a universal app.
If you build from source, `scripts/build-app.sh` still makes one universal app for both.
</details>

<details>
<summary><b>How does updating work?</b></summary>

Explorer checks the latest GitHub release once a day, or when you choose **Explorer ▸ Check for Updates…**.
If you click **Install and Relaunch**, it downloads the zip for your Mac's chip, checks it against the release's `SHA256SUMS.txt`, checks the app's bundle ID, version and code signature, replaces itself and opens the new version.
If anything fails, the current app stays as it was.
When Explorer can't replace itself, for example because it runs from a read-only location, it opens the release page instead.
</details>

<details>
<summary><b>Does it collect any data?</b></summary>

No. The app has no analytics.
Its only network requests go to GitHub: a daily check of the latest release, which sends nothing but the app version, and the download when you choose to install an update.
Turn the daily check off with **Explorer ▸ Check for Updates Automatically**.
</details>

## Build from source

Requires Xcode 16 or later with the Swift 6 toolchain.

```sh
git clone https://github.com/leeechsh/Explorer-for-mac.git
cd Explorer-for-mac
scripts/build-app.sh
open build/Explorer.app
```

| Command | What it does |
|---|---|
| `scripts/build-app.sh` | Universal release build (Apple silicon and Intel) |
| `ARCHS=arm64 scripts/build-app.sh` | Release build for one architecture (`arm64` or `x86_64`) |
| `CONFIG=debug scripts/build-app.sh` | Faster debug build for this Mac only |
| `swift test` | Runs the core unit tests |
| `python3 scripts/check-strings.py` | Finds missing or mismatched translations |
| `scripts/make-signing-cert.sh` | Creates a local signing certificate so privacy permissions survive rebuilds |
| `scripts/make-icon.sh` | Redraws the app icon from `scripts/make-icon.swift` |
| `scripts/make-dmg.sh` | Packs an app into a drag-to-install DMG |

### Releases

Releases are built by [GitHub Actions](.github/workflows/release.yml).

1. Set the new version in `Resources/Info.plist` (`CFBundleShortVersionString` and `CFBundleVersion`) and commit it.
2. Tag the commit and push the tag:

   ```sh
   git tag v1.6.0
   git push origin v1.6.0
   ```

The workflow runs the tests, builds a DMG and a zip for each of `arm64` and `x86_64`, and publishes them with `SHA256SUMS.txt` as a GitHub release.
The in-app updater uses the zips and the checksum file, so keep those names.
Running the workflow by hand from the Actions tab builds the files without publishing anything.

### Project structure

```
Sources/
  ExplorerCore/   File operations, sorting, history, path parsing, search, cloud status
  Explorer/       AppKit user interface, built in code without storyboards
Tests/
  ExplorerCoreTests/
Resources/        Info.plist, app icon and *.lproj strings (Korean source text is the key)
scripts/          Build, packaging, icon and translation checks
```

The core module depends only on Foundation and is covered by unit tests.
The app has no third-party dependencies.

## Contributing

Bug reports, ideas and pull requests are welcome.
Please read [CONTRIBUTING.md](CONTRIBUTING.md) first, and open an [issue](https://github.com/leeechsh/Explorer-for-mac/issues/new/choose) for bugs.

## Credits

Explorer for Mac started from [vp-k/explorer-for-mac](https://github.com/vp-k/explorer-for-mac) by vp, released under the MIT License.
This repository continues it independently with its own releases.

## License

Released under the [MIT License](LICENSE).

Windows and File Explorer are trademarks of Microsoft Corporation.
This project is not affiliated with or endorsed by Microsoft or Apple.
