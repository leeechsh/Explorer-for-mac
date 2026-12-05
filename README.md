<div align="center">

**English** · [한국어](README.ko.md) · [日本語](README.ja.md) · [简体中文](README.zh-CN.md) · [Español](README.es.md) · [Deutsch](README.de.md) · [Français](README.fr.md)

<img src="docs/images/icon.png" width="128" alt="Explorer for Mac icon">

# Explorer for Mac

**The Windows 11 File Explorer you already know, rebuilt natively for macOS.**

Enter opens. F2 renames. Cut and paste just works. Type a path into the address bar.<br>
All of it in a clean, native Mac window.

[![Latest release](https://img.shields.io/github/v/release/vp-k/explorer-for-mac?label=release&color=2f6fde)](https://github.com/vp-k/explorer-for-mac/releases/latest)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple)](#requirements)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Notarized](https://img.shields.io/badge/Apple-notarized-34c759)](#installation)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[**Download**](https://github.com/vp-k/explorer-for-mac/releases/latest) ·
[Features](#features) ·
[Shortcuts](#keyboard-shortcuts) ·
[Build from source](#build-from-source)

<br>

<img src="docs/images/demo-en.gif" width="820" alt="Demo: Enter opens, F2 renames, cut and paste, typing a path, This Mac, tabs">

</div>

## Why Explorer for Mac?

Switching from Windows means relearning how to manage files.
Finder renames when you press Return, has no real cut and paste, ignores Backspace, and hides the path.

Explorer for Mac keeps your Windows habits in a native Mac app.
It is not a port and not a web wrapper. It is written in Swift with AppKit, starts instantly and follows your system theme and language.

| You want to… | Explorer for Mac | Finder |
|---|---|---|
| Open the selected item | <kbd>Enter</kbd> | <kbd>⌘</kbd> <kbd>↓</kbd> (Return renames) |
| Rename | <kbd>F2</kbd> | <kbd>Return</kbd> |
| Cut and paste | <kbd>⌘</kbd> <kbd>X</kbd>, then <kbd>⌘</kbd> <kbd>V</kbd> | Copy, then <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>V</kbd> only |
| Go back | <kbd>Backspace</kbd> | <kbd>⌘</kbd> <kbd>[</kbd> |
| Go up one level | <kbd>⌥</kbd> <kbd>↑</kbd> | <kbd>⌘</kbd> <kbd>↑</kbd> |
| Type a path | <kbd>⌘</kbd> <kbd>L</kbd>, <kbd>⌥</kbd> <kbd>D</kbd> or <kbd>F4</kbd>, right in the address bar | A separate Go to Folder dialog |
| See folders first | Always, with natural number sorting | Needs a setting |
| Create a text file | New ▸ Text Document | Not available |
| Copy a file's path | Right-click ▸ Copy as path | Hold <kbd>⌥</kbd> and right-click |
| Paste into the same folder | `Report - Copy.txt` | `Report copy.txt` |
| Copy a folder over another | Merges the contents, as on Windows | Replaces the whole folder |

> [!TIP]
> Most <kbd>Ctrl</kbd> shortcuts from Windows work too. <kbd>Ctrl</kbd> <kbd>C</kbd> copies and <kbd>Ctrl</kbd> <kbd>V</kbd> pastes, even with a non-Latin input source.

## Features

### Navigation
- **Breadcrumb address bar.** Click a part of the path to jump there, or the `›` next to it to pick a subfolder.
- **Type any path.** Accepts `~`, Windows-style backslashes and `%USERPROFILE%`.
- **Tabs.** Open folders in new tabs, drag to reorder and switch with <kbd>Ctrl</kbd> <kbd>Tab</kbd>.
- **Navigation pane** with Home, Quick access, This Mac with drive usage, and Trash.
- **Quick access.** Pin a folder by dragging it in, from the right-click menu, or pin the folder you are in. Drag pinned folders to reorder them.
- **This Mac view.** Standard folders and every drive with its free space, like This PC on Windows.

### Files
- **Cut, copy and paste** between folders, tabs and windows. Cut items stay dimmed until pasted.
- **Undo and redo** for moves, copies, renames, new items and trash.
- **Conflict dialog** to replace, skip or keep both, with an option to apply to all.
- **Progress window** with speed, time left and Cancel. Cancelling rolls back what was copied.
- **New folder and new text document** in one click, ready to rename.
- **ZIP.** Compress to ZIP and Extract All. Non-English file names are marked as UTF-8.
- **Search** the current folder and below, with wildcards like `*.pdf`.

### Views
- **Details, List, Medium icons and Large icons**, switchable with <kbd>⌘</kbd> <kbd>1</kbd> to <kbd>⌘</kbd> <kbd>4</kbd>.
- **Sort** by name, date modified, type, size or date created. Folders always come first.
- **Preview pane** for images, text and anything Quick Look can show.
- **Properties window** with size, contents, dates and location.
- Toggles for **hidden items** and **file name extensions**.

### A real Mac app
- Light, dark or system theme.
- English, Korean, Japanese, Simplified Chinese, Spanish, German and French, following your system language.
- Universal binary for Apple silicon and Intel.
- Signed with a Developer ID and notarized by Apple.
- Tells you when a new version is out. No telemetry, no account.

## Screenshots

<table>
  <tr>
    <td width="50%"><img src="docs/images/this-mac.png" alt="This Mac view with folders and drives"></td>
    <td width="50%"><img src="docs/images/icons-dark.png" alt="Large icons view in dark mode"></td>
  </tr>
  <tr>
    <td align="center"><b>This Mac</b> with standard folders and drive usage</td>
    <td align="center"><b>Large icons</b> in dark mode</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/tabs.png" alt="Many tabs open with scroll arrows"></td>
    <td width="50%"><img src="docs/images/korean-dark.png" alt="Korean interface in dark mode"></td>
  </tr>
  <tr>
    <td align="center"><b>Tabs</b> that scroll when you open many</td>
    <td align="center"><b>Korean</b> interface, following the system language</td>
  </tr>
</table>

## Installation

With [Homebrew](https://brew.sh):

```sh
brew install --cask vp-k/tap/explorer-for-mac
```

Update later with `brew upgrade --cask explorer-for-mac`.

Or install it manually:

1. Download `Explorer-x.y.z.zip` from the [latest release](https://github.com/vp-k/explorer-for-mac/releases/latest).
2. Unzip it and drag **Explorer.app** into your **Applications** folder.
3. Open it.

The app is notarized by Apple, so it opens without security warnings.

### Requirements

- macOS 14 Sonoma or later
- Apple silicon or Intel Mac

### Permissions

macOS may ask for access the first time you open folders such as Desktop, Documents or Downloads.
Click **Allow** so Explorer can list them.
To browse everything without prompts, turn Explorer on in **System Settings ▸ Privacy & Security ▸ Full Disk Access**.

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

<details open>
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

</details>

<details open>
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

`Delete` here means the forward delete key, <kbd>Fn</kbd> <kbd>Backspace</kbd> on a MacBook.

## FAQ

<details>
<summary><b>Does it replace Finder?</b></summary>

No. Finder keeps running because macOS uses it for the desktop.
Explorer is a separate app you use instead of Finder windows.
Choose **Reveal in Finder** in the right-click menu whenever you need Finder.
</details>

<details>
<summary><b>Can I open a folder in Explorer from Terminal?</b></summary>

Yes.

```sh
open -a Explorer ~/Projects
```
</details>

<details>
<summary><b>Which languages are supported?</b></summary>

The app itself is in English, Korean, Japanese, Simplified Chinese, Spanish, German and French. It follows your system language and falls back to English.
This README is available in the same seven languages.
Translations live in `Resources/*.lproj`, and new languages are welcome.
</details>

<details>
<summary><b>Does it collect any data?</b></summary>

No. The app has no analytics.
Its only network request is a daily check of the latest version on GitHub, which sends nothing but the app version.
Turn it off with **Explorer ▸ Check for Updates Automatically**.
</details>

## Build from source

Requires Xcode 16 or later with the Swift 6 toolchain.

```sh
git clone https://github.com/vp-k/explorer-for-mac.git
cd explorer-for-mac
scripts/build-app.sh
open build/Explorer.app
```

| Command | What it does |
|---|---|
| `scripts/build-app.sh` | Universal release build, ad-hoc signed |
| `CONFIG=debug scripts/build-app.sh` | Faster debug build for this Mac only |
| `swift test` | Runs the core unit tests |
| `python3 scripts/check-strings.py` | Finds missing or mismatched translations |
| `scripts/package.sh` | Builds and zips a release |

To sign and notarize with your own Apple developer account:

```sh
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE=your-notarytool-profile \
scripts/package.sh
```

### Project structure

```
Sources/
  ExplorerCore/   File operations, sorting, history, path parsing, search, folder watching
  Explorer/       AppKit user interface, built in code without storyboards
Tests/
  ExplorerCoreTests/
Resources/
  en.lproj/       English strings
  ko.lproj/       Korean strings (Korean source text is the key)
  ja, zh-Hans, es, de, fr.lproj/   Japanese, Simplified Chinese, Spanish, German and French strings
scripts/          Build, packaging and translation checks
```

The core module depends only on Foundation and is covered by unit tests.
The app has no third-party dependencies.

## Contributing

Bug reports, ideas and pull requests are welcome.
Please read [CONTRIBUTING.md](CONTRIBUTING.md) first.
Questions and ideas are welcome in [Discussions](https://github.com/vp-k/explorer-for-mac/discussions).

If Explorer saves you some keystrokes, a ⭐ on GitHub helps other people coming from Windows find it.

## License

Explorer for Mac is released under the [MIT License](LICENSE).

Windows and File Explorer are trademarks of Microsoft Corporation.
This project is not affiliated with or endorsed by Microsoft or Apple.
