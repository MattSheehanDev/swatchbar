# Swatchbar

A menu bar color meter with the same sampling model as Digital Color Meter, plus a palette you can keep.

**Website:** [mattsheehandev.github.io/swatchbar](https://mattsheehandev.github.io/swatchbar/), with a live meter you can try in the browser.

The panel shows a magnified view of the pixels around the pointer. The aperture is the square in the middle; its pixels are averaged. Values can be native, native EDR, native EDR linear, sRGB, Display P3, Adobe RGB, BT.2020, or L\*a\*b\*, as decimal, hexadecimal, percentage, or float.

- **Pick** (⌥⌘P) arms one click. A clear shield covers the screen, the pointer turns into a crosshair, and that click is saved without reaching the app underneath. Escape cancels.
- **Save** keeps the color already under the pointer. Clicks do their normal job while the meter is only watching.
- Click a swatch to copy it, Option-click to delete it, or drag it into another app.
- **⌘L** locks the aperture. **⌘X** and **⌘Y** lock one axis, which is how you follow a gradient.
- **⇧⌘C** copies the color as text. Hexadecimal copies include the leading `#`. **⌥⌘C** copies a 512×512 swatch image. Click the color bar to copy that image too.
- **Follow pointer** keeps the reading live. Turn it off and the reading stays until the next Pick.
- **⌥⌘M** shows or hides the panel. **Shortcuts…**, on the panel and in the menu bar icon’s menu, lists every shortcut and runs it.

## Shortcuts

| Shortcut | Action |
| --- | --- |
| ⌥⌘M | Show or hide the panel |
| ⌥⌘P | Pick the next click, without clicking through |
| Esc | Cancel pick |
| ⌘S | Save the color already under the pointer |
| ⇧⌘C | Copy the reading as text |
| ⌥⌘C | Copy a 512×512 swatch image |
| ⌘X / ⌘Y | Lock one axis |
| ⌘L | Lock the aperture |
| ⌘Q | Quit |

Right-click the menu bar icon for the same commands. Click a saved swatch to copy its color, Option-click to delete it, or drag it into another app.

## Permissions

The first launch asks for Screen Recording. Without it, the meter cannot read pixels. macOS ties that permission to the app’s bundle id and signature, so a rebuild signed differently can ask again.

The app is ad-hoc signed. If macOS blocks the first open, go to **System Settings → Privacy & Security** and choose **Open Anyway**, or from Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/Swatchbar.app && open /Applications/Swatchbar.app
```

## Build from source

Requires macOS 26 and a Swift 6.2+ toolchain. The Xcode Command Line Tools are enough; full Xcode isn’t required.

```bash
make run       # build build/Swatchbar.app and launch it
make install   # copy to /Applications and launch
make test      # run the test suite
make clean     # remove build output
```

`make app` builds the release binary with SwiftPM and wraps it in an ad-hoc signed `.app` bundle (see `scripts/bundle.sh`). The app runs as a menu bar–only agent (`LSUIElement`), so it has no Dock icon.

Use `make test` rather than plain `swift test`: with only the Command Line Tools installed, incremental rebuilds lose the Swift Testing macro plugin, and the Makefile passes its path explicitly.

## Project layout

```
Sources/SwatchbarCore/   sampling, color math, palette, swatch image
Sources/Swatchbar/       menu bar UI, panel, pick shield, shortcuts
Tests/SwatchbarCoreTests Swift Testing suite
scripts/bundle.sh        Builds and packages Swatchbar.app
docs/                    GitHub Pages site
```

## Website

Project page: https://mattsheehandev.github.io/swatchbar/ (served by GitHub Pages from `docs/`).
