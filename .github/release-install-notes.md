## Install

1. Download **Swatchbar.zip** below and unzip it.
2. Move **Swatchbar.app** to your Applications folder and open it.
3. macOS will block it the first time because it isn't notarized. Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to Swatchbar.
4. Allow Swatchbar under **System Settings → Privacy & Security → Screen & System Audio Recording**, then reopen it.

Or, from Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/Swatchbar.app && open /Applications/Swatchbar.app
```

Requires macOS 26 or later. Universal build for Apple Silicon and Intel.
