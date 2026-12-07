# Contributing

Thanks for helping improve Explorer for Mac.

## Reporting bugs

Open an [issue](https://github.com/leeechsh/Explorer-for-mac/issues/new/choose) and include:

- macOS version and chip (Apple silicon or Intel)
- App version, from **Explorer ▸ About Explorer**
- Steps to reproduce, what you expected and what happened
- A screenshot if the problem is visual

## Suggesting features

The goal is to match how Windows 11 File Explorer behaves while looking at home on macOS.
When you suggest a feature, describe how it works on Windows and why it matters to you.

## Pull requests

1. Fork the repository and create a branch from `main`.
2. Build and test before you push.

   ```sh
   swift test
   python3 scripts/check-strings.py
   CONFIG=debug scripts/build-app.sh && open build/Explorer.app
   ```

3. Keep each pull request focused on one change.
4. Describe what you changed and how you tested it. Add screenshots for UI changes.

### Code style

- Swift 6 with strict concurrency. UI code runs on the main actor.
- File operations and other logic without UI belong in `ExplorerCore`, with unit tests.
- The UI is built in code with AppKit. Please do not add storyboards or third-party dependencies.

### Translations

User-facing strings use the Korean source text as the key.

- In the app, wrap strings with `L("…")`. In `ExplorerCore`, use `CL("…")`.
- Add the English text to `Resources/en.lproj/Localizable.strings` or `Core.strings`.
- Run `python3 scripts/check-strings.py` to catch missing keys.

To add a new language, create `Resources/<code>.lproj` with translated copies of the English files,
and add the code to `CFBundleLocalizations` in `Resources/Info.plist`.

The README is kept in English (`README.md`) and Simplified Chinese (`README.zh-CN.md`). Update both when you change one.

## License

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
