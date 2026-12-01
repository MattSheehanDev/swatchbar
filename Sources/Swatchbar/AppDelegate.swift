import AppKit
import SwatchbarCore
import simd

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: MeterController!
    private var hotKey: HotKey?
    private var pickHotKey: HotKey?
    private var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--self-test") {
            Task { await self.runSelfTest() }
            return
        }
        migrateLegacyDefaults()
        let palette = PaletteStore()
        controller = MeterController(palette: palette)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let image = NSImage(systemSymbolName: "eyedropper", accessibilityDescription: "Swatchbar") {
            image.isTemplate = true
            statusItem.button?.image = image
        }
        statusItem.button?.toolTip = "Swatchbar (⌥⌘M, pick with ⌥⌘P)"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusClicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        controller.statusItem = statusItem
        if CommandLine.arguments.contains("--show") {
            controller.show()
        }
        controller.onIconColor = { [weak self] color in
            self?.showIcon(color)
        }

        let hotKey = HotKey.toggleMeter()
        hotKey.setHandler { [weak self] in
            self?.controller.toggle()
        }
        self.hotKey = hotKey

        let pickHotKey = HotKey.pickColor()
        pickHotKey.setHandler { [weak self] in
            self?.controller.togglePick()
        }
        self.pickHotKey = pickHotKey
        installMainMenu()
    }

    /// The first Swatchbar launch keeps the palette and settings saved under the old name.
    private func migrateLegacyDefaults() {
        let oldID = "com.matthewsheehan.colormeter"
        guard let newID = Bundle.main.bundleIdentifier, newID != oldID else { return }
        let old = UserDefaults.standard.persistentDomain(forName: oldID) ?? [:]
        guard !old.isEmpty else { return }
        var merged = UserDefaults.standard.persistentDomain(forName: newID) ?? [:]
        var changed = false
        for (key, value) in old where merged[key] == nil {
            merged[key] = value
            changed = true
        }
        if changed {
            UserDefaults.standard.setPersistentDomain(merged, forName: newID)
        }
    }

    private func installMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Swatchbar")
        let quit = NSMenuItem(title: "Quit Swatchbar", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        appMenu.addItem(quit)
        appItem.submenu = appMenu
        main.addItem(appItem)

        let helpItem = NSMenuItem()
        helpItem.submenu = ShortcutHelp.menu(target: controller)
        main.addItem(helpItem)

        NSApp.mainMenu = main
    }

    @objc private func statusClicked() {
        guard let event = NSApp.currentEvent else { return }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showStatusMenu()
            return
        }
        controller.toggle()
    }

    private func showStatusMenu() {
        guard let button = statusItem.button else { return }
        let menu = NSMenu()
        let show = NSMenuItem(title: "Show Swatchbar", action: #selector(showMeter), keyEquivalent: "")
        show.target = self
        menu.addItem(show)
        let pick = NSMenuItem(title: "Pick Color", action: #selector(pickColor), keyEquivalent: "")
        pick.target = self
        menu.addItem(pick)
        menu.addItem(.separator())
        let help = NSMenuItem(title: "Help", action: nil, keyEquivalent: "")
        help.submenu = ShortcutHelp.menu(target: controller)
        menu.addItem(help)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Swatchbar", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func showMeter() {
        controller.show()
    }

    @objc private func pickColor() {
        controller.togglePick()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func runSelfTest() async {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 280, height: 280),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let sample = SIMD3<Double>(0.25, 0.5, 0.75)
        window.isOpaque = true
        window.hasShadow = false
        window.level = .floating
        window.backgroundColor = NSColor(srgbRed: sample.x, green: sample.y, blue: sample.z, alpha: 1)
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = CGColor(srgbRed: sample.x, green: sample.y, blue: sample.z, alpha: 1)
        window.contentView = view
        if let screen = NSScreen.main {
            let visible = screen.visibleFrame
            window.setFrameOrigin(NSPoint(x: visible.midX - 140, y: visible.midY - 140))
        }
        window.orderFrontRegardless()
        try? await Task.sleep(nanoseconds: 500_000_000)
        if !CGPreflightScreenCaptureAccess() {
            _ = CGRequestScreenCaptureAccess()
        }
        let point = CGPoint(x: window.frame.midX, y: window.frame.midY)
        do {
            let frame = try await ScreenSampler().capture(at: point, sourcePixels: 5, extended: false)
            let average = frame.grid.average(aperture: 1) ?? SIMD3<Double>.zero
            let reading = ColorMath.reading(average: average, source: frame.colorSpace, mode: .sRGB, format: .hexadecimal)
            let name = frame.colorSpace.name.map { $0 as String } ?? "unnamed"
            let info = frame.image.bitmapInfo.rawValue
            print("SELFTEST text=\(reading.text) sRGB=\(reading.sRGB) raw=\(average) space=\(name) image=\(frame.image.width)x\(frame.image.height) bitmap=\(info) alpha=\(frame.image.alphaInfo.rawValue) bpc=\(frame.image.bitsPerComponent)")
            print("SELFTEST pixels \(frame.grid.pixels)")
            let ok = abs(reading.sRGB.x - sample.x) < 0.05
                && abs(reading.sRGB.y - sample.y) < 0.05
                && abs(reading.sRGB.z - sample.z) < 0.05
            print("SELFTEST target=\(sample) ok=\(ok)")
            exit(ok ? 0 : 1)
        } catch {
            print("SELFTEST error \(error)")
            exit(2)
        }
    }

    private func showIcon(_ color: NSColor?) {
        guard let button = statusItem.button else { return }
        if let color {
            button.image = Self.swatchIcon(color)
        } else if let image = NSImage(systemSymbolName: "eyedropper", accessibilityDescription: "Swatchbar") {
            image.isTemplate = true
            button.image = image
        }
    }

    private static func swatchIcon(_ color: NSColor) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size)
        image.lockFocus()
        let rect = NSRect(x: 1.5, y: 1.5, width: 15, height: 15)
        color.setFill()
        NSBezierPath(ovalIn: rect).fill()
        NSColor.labelColor.withAlphaComponent(0.35).setStroke()
        let outline = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
        outline.lineWidth = 1
        outline.stroke()
        image.unlockFocus()
        return image
    }
}
