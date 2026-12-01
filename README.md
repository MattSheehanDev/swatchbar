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

## Install

**[Download Swatchbar.zip](https://github.com/MattSheehanDev/swatchbar/releases/latest/download/Swatchbar.zip)** (macOS 26 or later, Apple Silicon and Intel)

1. Unzip it and move **Swatchbar.app** to your Applications folder.
2. Open it. macOS blocks it the first time because the app isn't notarized.
3. Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to Swatchbar.
4. Allow Swatchbar under **Privacy & Security → Screen & System Audio Recording**, then reopen it.

Or skip steps 2–3 from Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/Swatchbar.app && open /Applications/Swatchbar.app
```

All versions are on the [Releases page](https://github.com/MattSheehanDev/swatchbar/releases).

## Build from source

Requires macOS 26 and a Swift 6.2+ toolchain. The Xcode Command Line Tools are enough; full Xcode isn’t required.

```bash
make run       # build build/Swatchbar.app and launch it
make install   # copy to /Applications and launch
make test      # run the test suite
make clean     # remove build output
make package VERSION=1.2.0   # build a universal app and build/Swatchbar.zip locally
```

`make app` builds the release binary with SwiftPM and wraps it in an ad-hoc signed `.app` bundle (see `scripts/bundle.sh`). The app runs as a menu bar–only agent (`LSUIElement`), so it has no Dock icon.

Use `make test` rather than plain `swift test`: with only the Command Line Tools installed, incremental rebuilds lose the Swift Testing macro plugin, and the Makefile passes its path explicitly.

## Releasing

Releases are automatic. Every push to `main` runs the [Release workflow](.github/workflows/release.yml), which runs the tests and then [semantic-release](https://semantic-release.gitbook.io). semantic-release reads the [Conventional Commits](https://www.conventionalcommits.org) since the last `v*` tag and picks the next version:

| Commit message | Release |
| --- | --- |
| `fix: loupe clips the edge pixel` or `perf: …` | Patch, e.g. 1.1.0 → 1.1.1 |
| `feat: add a 16× zoom` | Minor, e.g. 1.1.0 → 1.2.0 |
| `feat!: require macOS 27`, or a `BREAKING CHANGE:` footer | Major, e.g. 1.1.0 → 2.0.0 |
| `docs:`, `chore:`, `ci:`, `test:`, `refactor:`, `style:`, `build:` | No release |

When a release is due, it builds a universal `Swatchbar.zip`, tags `v<version>`, and publishes a GitHub release with the zip attached and notes grouped by commit type. The download link above always gets the newest release.

Commits that don't follow the format are ignored, so a typo like `feature:` won't release. To preview the next version without publishing, run the workflow manually from the Actions tab; that does a dry run.

## Project layout

```
Sources/SwatchbarCore/   sampling, color math, palette, swatch image
Sources/Swatchbar/       menu bar UI, panel, pick shield, shortcuts
Tests/SwatchbarCoreTests Swift Testing suite
scripts/bundle.sh        Builds Swatchbar.app
scripts/package.sh       Builds the universal app and Swatchbar.zip
docs/                    GitHub Pages site
.releaserc.json          semantic-release configuration
.github/workflows/       Release workflow
```

## Website

Project page: https://mattsheehandev.github.io/swatchbar/ (served by GitHub Pages from `docs/`).
