# Localshot

Localshot is a local-only, Apple Silicon-native macOS screenshot utility inspired by the fast selection and annotation workflow of Lightshot.

## Requirements

- macOS 14 or newer
- Apple Silicon Mac
- Swift 6 command-line tools, or Xcode 16+

## Download

Download the latest build from [GitHub Releases](https://github.com/eabeukes/LocalShot/releases/latest), unzip it, and move `Localshot.app` to Applications. Releases are built by GitHub Actions. Because Localshot is distributed directly from GitHub rather than through Apple, macOS will ask you to confirm opening it the first time.

## Build

```sh
./scripts/build-app.sh
open build/Localshot.app
```

Before testing a newly built binary, manually add that Localshot app to **System Settings → Privacy & Security → Screen & System Audio Recording**. Ad-hoc test builds are treated as new binaries by macOS, so this permission step is required again after each rebuild.

## Use

- Press **Shift-Command-9** or choose **Take Screenshot** from the menu-bar icon.
- Every attached display dims together. Move the pointer to any display, then begin the selection there.
- Drag to select an area. Drag inside to move it or use its eight handles to resize.
- Annotate with freehand, line, arrow, ellipse, rectangle, highlighter, text, and color tools.
- Use the bottom bar to Share, Print, Copy, Save, or Close.
- Press Escape to cancel, Command-C to copy, Command-S to save, Command-P to print, or Command-Z to undo.

All image processing is local. Localshot has no account, telemetry, upload, or image-search service.

Release builds use Sparkle to check the latest GitHub Release for updates. Each update archive is cryptographically signed. Choose **Check for Updates…** from the menu-bar menu to check manually; Sparkle also offers automatic update checks and downloads.

## License

Localshot is source-available under the [PolyForm Strict License 1.0.0](LICENSE). It may be used only for noncommercial purposes and may not be modified or redistributed.

Release maintainers should follow [RELEASING.md](RELEASING.md).

The build script runs deterministic selection, multi-display handoff, toolbar placement, crop-orientation, and Retina-scale checks before packaging. You can also run them directly after a release build with:

```sh
.build/arm64-apple-macosx/release/Localshot --self-test
```
