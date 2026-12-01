import AppKit
import Carbon
import SwatchbarCore

@MainActor
final class MeterController: NSObject, NSWindowDelegate {
    let palette: PaletteStore
    weak var statusItem: NSStatusItem?
    var onIconColor: ((NSColor?) -> Void)?

    private var panel: MeterPanel!
    private let sampler = ScreenSampler()
    private let loupe = LoupeView()
    private let swatch = SwatchView()
    private var channelTitles: [NSTextField] = []
    private var channelValues: [NSTextField] = []
    private let clippedLabel = NSTextField(labelWithString: "Clipped")
    private let pointerLabel = NSTextField(labelWithString: "")
    private let apertureValue = NSTextField(labelWithString: "1 × 1")
    private let apertureSlider = NSSlider()
    private let valueLabel = NSTextField(labelWithString: "—")
    private let spacePopup = NSPopUpButton()
    private let formatControl = NSSegmentedControl()
    private let copyTextButton = NSButton()
    private let copyImageButton = NSButton()
    private let saveButton = NSButton()
    private let pickButton = NSButton()
    private let paletteView = PaletteView()
    private let paletteScroll = NSScrollView()
    private let emptyPaletteLabel = NSTextField(wrappingLabelWithString: "Nothing saved yet. Pick or Save keeps a color here.")
    private let clearButton = NSButton()
    private let magnificationControl = NSSegmentedControl()
    private let lockXButton = NSButton(checkboxWithTitle: "Lock X", target: nil, action: nil)
    private let lockYButton = NSButton(checkboxWithTitle: "Lock Y", target: nil, action: nil)
    private let lockPositionButton = NSButton(checkboxWithTitle: "Lock Position", target: nil, action: nil)
    private let continuousSwitch = NSSwitch()
    private let locationSwitch = NSSwitch()
    private let hintLabel = NSTextField(wrappingLabelWithString: "")
    private let helpButton = NSButton()
    private let permissionLabel = NSTextField(wrappingLabelWithString: "Swatchbar needs Screen Recording to read the pixels under the pointer.")
    private let permissionButton = NSButton()

    private var settings: Settings
    private var reading: Reading?
    private var lastGrid: PixelGrid?
    private var lastSpace: CGColorSpace?
    private var lastCaptureWasExtended = false
    private var frozenPoint: CGPoint?
    private var lockX: CGFloat?
    private var lockY: CGFloat?
    private var timer: Timer?
    private var inFlight = false
    private var dirty = true
    private var generation = 0
    private var noteTimer: Timer?
    private var picking = false
    private var shields: [PickShield] = []
    private var cursorPushed = false
    private var escapeMonitor: Any?
    private var copyHotKeys: [HotKey] = []
    private var copyKeyMonitor: Any?
    private var iconStamp = ""
    private var askedForPermission = false
    private let magnifications = [1, 2, 4, 8]

    init(palette: PaletteStore) {
        self.palette = palette
        self.settings = Settings.load()
        super.init()
        buildPanel()
        applySettingsToControls()
        palette.onChange = { [weak self] in self?.reloadPalette() }
        paletteView.onCopy = { [weak self] color in self?.copy(color) }
        paletteView.onDelete = { [weak self] color in self?.palette.remove(id: color.id) }
        reloadPalette()
        installEscapeMonitor()
        startTimer()
    }

    func toggle() {
        if panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    func show() {
        positionNearStatusItem()
        panel.makeKeyAndOrderFront(nil)
        installCopyHotKeys()
        dirty = true
        startTimer()
        if !CGPreflightScreenCaptureAccess(), !askedForPermission {
            askedForPermission = true
            _ = CGRequestScreenCaptureAccess()
            dirty = true
        }
    }

    func hide() {
        cancelPick()
        copyHotKeys = []
        if let copyKeyMonitor {
            NSEvent.removeMonitor(copyKeyMonitor)
            self.copyKeyMonitor = nil
        }
        panel.orderOut(nil)
        stopTimer()
        onIconColor?(nil)
        iconStamp = ""
    }

    func togglePick() {
        if picking {
            cancelPick()
        } else {
            beginPick()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hide()
        return false
    }

    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        updatePointerReadout()
        guard panel.isVisible else { return }
        guard settings.updateContinuously || dirty else { return }
        guard !inFlight else { return }
        beginCapture(at: currentPoint(), save: false)
    }

    /// A click and the live meter share one in-flight capture. The click takes the token, so a live
    /// sample that finishes later cannot discard the save, and the timer will not start another
    /// sample until the click's screenshot has been saved.
    private func beginCapture(at point: CGPoint, save: Bool) {
        generation += 1
        let token = generation
        inFlight = true
        if !save { dirty = false }
        Task {
            await capture(at: point, save: save, token: token)
            if token == generation {
                inFlight = false
            }
        }
    }

    private func capture(at point: CGPoint, save: Bool, token: Int) async {
        guard CGPreflightScreenCaptureAccess() else {
            guard token == generation else { return }
            showPermission(true)
            dirty = true
            return
        }
        showPermission(false)
        let pixels = CaptureGeometry.sourcePixelCount(
            scale: screenScale(at: point),
            magnification: settings.magnification
        )
        let extended = settings.mode.wantsExtendedCapture
        do {
            let frame = try await sampler.capture(at: point, sourcePixels: pixels, extended: extended)
            guard token == generation, panel.isVisible else { return }
            lastCaptureWasExtended = extended
            lastGrid = frame.grid
            lastSpace = frame.colorSpace
            loupe.image = frame.image
            applyMath()
            if save { commitSave() }
        } catch SamplerError.permissionDenied {
            guard token == generation else { return }
            permissionLabel.stringValue = "Swatchbar needs Screen Recording to read the pixels under the pointer."
            showPermission(true)
            dirty = true
        } catch {
            guard token == generation else { return }
            permissionLabel.stringValue = "Couldn’t read the screen. \(error.localizedDescription)"
            permissionLabel.isHidden = false
            permissionButton.isHidden = true
            dirty = true
            print("Swatchbar capture failed: \(error)")
        }
    }

    private func beginPick() {
        guard !picking else { return }
        if !panel.isVisible { show() }
        picking = true
        shields = NSScreen.screens.map { screen in
            let shield = PickShield(frame: screen.frame)
            shield.onClick = { [weak self] point in
                self?.finishPick(at: point)
            }
            shield.onCancel = { [weak self] in
                self?.cancelPick()
            }
            return shield
        }
        for shield in shields {
            shield.orderFrontRegardless()
        }
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 2)
        panel.orderFrontRegardless()
        shields.first?.makeKey()
        if !cursorPushed {
            NSCursor.crosshair.push()
            cursorPushed = true
        }
        refreshPickAppearance()
        updateHint()
    }

    private func finishPick(at point: CGPoint) {
        guard picking else { return }
        cancelPick()
        DispatchQueue.main.async { [weak self] in
            self?.sampleAndSave(at: point)
        }
    }

    private func cancelPick() {
        guard picking || !shields.isEmpty else { return }
        picking = false
        for shield in shields {
            shield.orderOut(nil)
        }
        shields = []
        panel.level = .floating
        if cursorPushed {
            NSCursor.pop()
            cursorPushed = false
        }
        refreshPickAppearance()
        updateHint()
    }

    private func sampleAndSave(at point: CGPoint) {
        let sampleAt = SamplePoint.resolve(mouse: point, lockX: lockX, lockY: lockY)
        if !settings.updateContinuously {
            frozenPoint = sampleAt
        }
        beginCapture(at: sampleAt, save: true)
    }

    private func currentPoint() -> CGPoint {
        let mouse = NSEvent.mouseLocation
        let base = settings.updateContinuously ? mouse : (frozenPoint ?? mouse)
        return SamplePoint.resolve(mouse: base, lockX: lockX, lockY: lockY)
    }

    private func applyMath() {
        guard let lastGrid, let lastSpace,
              let average = lastGrid.average(aperture: settings.aperture) else { return }
        let reading = ColorMath.reading(
            average: average,
            source: lastSpace,
            mode: settings.mode,
            format: settings.format
        )
        if let bounds = PixelGrid.apertureBounds(
            width: lastGrid.width,
            height: lastGrid.height,
            aperture: settings.aperture
        ) {
            loupe.aperture = (bounds.x, bounds.y, bounds.side)
            loupe.pixelWidth = lastGrid.width
            loupe.pixelHeight = lastGrid.height
        }
        loupe.needsDisplay = true
        show(reading)
    }

    private func show(_ reading: Reading) {
        self.reading = reading
        let color = NSColor(srgbRed: reading.sRGB.x, green: reading.sRGB.y, blue: reading.sRGB.z, alpha: 1)
        swatch.color = color
        valueLabel.stringValue = reading.text
        valueLabel.toolTip = reading.text
        for index in 0..<3 {
            channelTitles[index].stringValue = reading.labels[index]
            channelValues[index].stringValue = reading.formatted[index]
        }
        clippedLabel.isHidden = !reading.clipped
        panel.subtitle = reading.text
        copyTextButton.isEnabled = true
        copyImageButton.isEnabled = true
        saveButton.isEnabled = true
        let stamp = reading.formatted.joined(separator: " ")
        if stamp != iconStamp {
            iconStamp = stamp
            onIconColor?(color)
        }
    }

    private func commitSave() {
        guard let reading else { return }
        let saved = palette.add(
            red: reading.sRGB.x,
            green: reading.sRGB.y,
            blue: reading.sRGB.z,
            text: reading.text,
            spaceName: reading.mode.title,
            clipped: reading.clipped
        )
        if saved != nil {
            flash("Saved \(reading.text)")
        }
    }

    private func copy(_ color: SavedColor) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(color.text, forType: .string)
        flash("Copied \(color.text)")
    }

    private func flash(_ text: String) {
        hintLabel.stringValue = text
        hintLabel.textColor = .labelColor
        noteTimer?.invalidate()
        noteTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateHint() }
        }
    }

    private func updatePointerReadout() {
        pointerLabel.isHidden = !settings.showMouseLocation
        guard settings.showMouseLocation else { return }
        let point = NSEvent.mouseLocation
        pointerLabel.stringValue = String(format: "x %.0f    y %.0f", point.x.rounded(), point.y.rounded())
    }

    private func updateHint() {
        hintLabel.textColor = .secondaryLabelColor
        if picking {
            hintLabel.stringValue = "Click the color you want. It will not click through. Escape cancels."
        } else if settings.updateContinuously {
            hintLabel.stringValue = "Pick saves the next click. Save keeps the color already under the pointer."
        } else {
            hintLabel.stringValue = "The reading stays where it is. Pick to take a new one."
        }
    }

    private func refreshPickAppearance() {
        let symbol = picking ? "xmark" : "eyedropper"
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        pickButton.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        pickButton.imagePosition = .imageLeading
        pickButton.title = picking ? "Cancel" : "Pick Color"
        pickButton.bezelColor = picking ? .systemOrange : .controlAccentColor
        pickButton.contentTintColor = .white
        pickButton.toolTip = picking
            ? "Stop picking (Escape)"
            : "Save the next click without clicking through (⌥⌘P)"
    }

    private func showPermission(_ needed: Bool) {
        permissionLabel.isHidden = !needed
        permissionButton.isHidden = !needed
    }

    private func screenScale(at point: CGPoint) -> CGFloat {
        NSScreen.screens.first { $0.frame.contains(point) }?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    private func installEscapeMonitor() {
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            var cancel = false
            MainActor.assumeIsolated {
                if let self, self.picking, event.keyCode == 53 {
                    self.cancelPick()
                    cancel = true
                }
            }
            return cancel ? nil : event
        }
    }

    private func positionNearStatusItem() {
        panel.contentView?.layoutSubtreeIfNeeded()
        if let fitting = panel.contentView?.fittingSize {
            panel.setContentSize(NSSize(width: max(fitting.width, 344), height: fitting.height))
        }
        guard let button = statusItem?.button, let window = button.window else {
            panel.center()
            return
        }
        let anchor = window.convertToScreen(button.frame)
        let screen = window.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? panel.frame
        if panel.frame.height > visible.height - 16, let content = panel.contentView {
            let overflow = panel.frame.height - (visible.height - 16)
            panel.setContentSize(NSSize(width: content.frame.width, height: max(200, content.frame.height - overflow)))
        }
        var frame = panel.frame
        frame.origin.x = min(max(anchor.midX - frame.width / 2, visible.minX + 8), visible.maxX - frame.width - 8)
        var y = anchor.minY - frame.height - 6
        if y < visible.minY + 8 {
            y = visible.maxY - frame.height - 8
        }
        frame.origin.y = min(max(y, visible.minY + 8), visible.maxY - frame.height - 8)
        panel.setFrame(frame, display: true)
        reloadPalette()
    }

    private func reloadPalette() {
        let newestFirst = Array(palette.colors.reversed())
        paletteView.colors = newestFirst
        let width = max(paletteScroll.contentSize.width, 300)
        let height = max(paletteView.preferredHeight(forWidth: width), 1)
        paletteView.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let empty = palette.colors.isEmpty
        emptyPaletteLabel.isHidden = !empty
        paletteScroll.isHidden = empty
        clearButton.isHidden = empty
    }

    private func updateApertureRange() {
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let maxPixels = CaptureGeometry.sourcePixelCount(scale: scale, magnification: settings.magnification)
        apertureSlider.minValue = 1
        apertureSlider.maxValue = Double(max(maxPixels, 1))
        settings.aperture = min(max(settings.aperture, 1), maxPixels)
        apertureSlider.doubleValue = Double(settings.aperture)
        apertureValue.stringValue = "\(settings.aperture) × \(settings.aperture)"
    }

    private func syncLockButtons() {
        lockXButton.state = lockX == nil ? .off : .on
        lockYButton.state = lockY == nil ? .off : .on
        lockPositionButton.state = (lockX != nil && lockY != nil) ? .on : .off
    }

    @objc private func spaceChanged() {
        guard let raw = spacePopup.selectedItem?.representedObject as? String,
              let mode = MeterColorSpace(rawValue: raw) else { return }
        let needsCapture = mode.wantsExtendedCapture != lastCaptureWasExtended
        settings.mode = mode
        updateFormatAvailability()
        saveSettings()
        if needsCapture || lastGrid == nil {
            dirty = true
        } else {
            applyMath()
        }
    }

    @objc private func formatChanged() {
        let index = formatControl.selectedSegment
        guard ValueFormat.allCases.indices.contains(index) else { return }
        settings.format = ValueFormat.allCases[index]
        saveSettings()
        applyMath()
    }

    @objc private func apertureChanged() {
        settings.aperture = Int(apertureSlider.doubleValue.rounded())
        settings.aperture = min(max(settings.aperture, Int(apertureSlider.minValue)), Int(apertureSlider.maxValue))
        apertureSlider.doubleValue = Double(settings.aperture)
        apertureValue.stringValue = "\(settings.aperture) × \(settings.aperture)"
        saveSettings()
        applyMath()
    }

    @objc private func magnificationChanged() {
        let index = magnificationControl.selectedSegment
        guard magnifications.indices.contains(index) else { return }
        settings.magnification = magnifications[index]
        updateApertureRange()
        saveSettings()
        dirty = true
    }

    @objc private func lockXChanged() {
        lockX = lockXButton.state == .on ? currentPoint().x : nil
        syncLockButtons()
    }

    @objc private func lockYChanged() {
        lockY = lockYButton.state == .on ? currentPoint().y : nil
        syncLockButtons()
    }

    @objc private func lockPositionChanged() {
        if lockPositionButton.state == .on {
            let point = currentPoint()
            lockX = point.x
            lockY = point.y
        } else {
            lockX = nil
            lockY = nil
        }
        syncLockButtons()
    }

    @objc private func continuousChanged() {
        settings.updateContinuously = continuousSwitch.state == .on
        if settings.updateContinuously {
            frozenPoint = nil
            dirty = true
        } else {
            frozenPoint = currentPoint()
        }
        saveSettings()
        updateHint()
    }

    @objc private func mouseLocationChanged() {
        settings.showMouseLocation = locationSwitch.state == .on
        saveSettings()
        updatePointerReadout()
    }

    @objc private func togglePickClicked() {
        togglePick()
    }

    @objc private func copyText() {
        guard let reading else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(reading.text, forType: .string)
        flash("Copied \(reading.text)")
    }

    @objc private func copyImage() {
        guard let reading else { return }
        guard let png = SwatchImage.png(red: reading.sRGB.x, green: reading.sRGB.y, blue: reading.sRGB.z),
              let tiff = SwatchImage.tiff(red: reading.sRGB.x, green: reading.sRGB.y, blue: reading.sRGB.z) else {
            flash("Couldn't copy the image")
            return
        }
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        item.setData(tiff, forType: .tiff)
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.writeObjects([item]) else {
            flash("Couldn't copy the image")
            return
        }
        flash("Copied a \(SwatchImage.side)×\(SwatchImage.side) image")
    }

    /// Button key equivalents only arrive when this app is active. The panel stays in the background,
    /// so the documented shortcuts are real hotkeys for as long as it is open.
    private func installCopyHotKeys() {
        guard copyHotKeys.isEmpty else { return }
        let text = HotKey.copyText()
        text.setHandler { [weak self] in self?.copyText() }
        let image = HotKey.copyImage()
        image.setHandler { [weak self] in self?.copyImage() }
        copyHotKeys = [text, image]
        // ⌥⌘C is not a reliable button key equivalent: Option changes the character AppKit matches.
        copyKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard event.keyCode == UInt16(kVK_ANSI_C), flags == [.command, .option] else { return event }
            MainActor.assumeIsolated { self?.copyImage() }
            return nil
        }
    }

    @objc private func saveCurrent() {
        commitSave()
    }

    @objc private func allowAccess() {
        _ = CGRequestScreenCaptureAccess()
        if !CGPreflightScreenCaptureAccess() {
            let candidates = [
                "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture",
                "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
            ]
            for candidate in candidates {
                if let url = URL(string: candidate), NSWorkspace.shared.open(url) { break }
            }
        }
        dirty = true
    }

    @objc private func clearPalette() {
        let alert = NSAlert()
        alert.messageText = "Clear the saved palette?"
        alert.informativeText = "This removes every saved color."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Clear")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: panel) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            MainActor.assumeIsolated { self?.palette.clear() }
        }
    }

    @objc private func showHelp(_ sender: NSButton) {
        let menu = ShortcutHelp.menu(target: self)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc func helpToggle() {
        toggle()
    }

    @objc func helpPick() {
        if !panel.isVisible { show() }
        if !picking { togglePick() }
    }

    @objc func helpCancelPick() {
        cancelPick()
    }

    @objc func helpSave() {
        if !panel.isVisible { show() }
        saveCurrent()
    }

    @objc func helpCopyText() {
        if !panel.isVisible { show() }
        copyText()
    }

    @objc func helpCopyImage() {
        if !panel.isVisible { show() }
        copyImage()
    }

    @objc func helpLockX() {
        if !panel.isVisible { show() }
        lockXButton.performClick(nil)
    }

    @objc func helpLockY() {
        if !panel.isVisible { show() }
        lockYButton.performClick(nil)
    }

    @objc func helpLockPosition() {
        if !panel.isVisible { show() }
        lockPositionButton.performClick(nil)
    }

    @objc func helpQuit() {
        NSApp.terminate(nil)
    }

    private func saveSettings() {
        settings.save()
    }

    private func applySettingsToControls() {
        select(spacePopup, raw: settings.mode.rawValue)
        if let index = ValueFormat.allCases.firstIndex(of: settings.format) {
            formatControl.selectedSegment = index
        }
        updateFormatAvailability()
        if let index = magnifications.firstIndex(of: settings.magnification) {
            magnificationControl.selectedSegment = index
        }
        updateApertureRange()
        continuousSwitch.state = settings.updateContinuously ? .on : .off
        locationSwitch.state = settings.showMouseLocation ? .on : .off
        updatePointerReadout()
        updateHint()
        showPermission(false)
    }

    private func updateFormatAvailability() {
        let enabled = settings.mode.usesValueFormat
        formatControl.isEnabled = enabled
        formatControl.toolTip = enabled
            ? "How the channel numbers are written"
            : "L*a*b* is always shown as Lab numbers"
    }

    private func select(_ popup: NSPopUpButton, raw: String) {
        for item in popup.itemArray where (item.representedObject as? String) == raw {
            popup.select(item)
            return
        }
    }

    private func buildPanel() {
        let panel = MeterPanel(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 640),
            styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "Swatchbar"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        self.panel = panel

        panel.titlebarSeparatorStyle = .none
        loupe.translatesAutoresizingMaskIntoConstraints = false
        loupe.toolTip = "Pixels around the pointer. The square is what gets averaged."
        loupe.setAccessibilityLabel("Magnified pixels under the pointer")

        swatch.translatesAutoresizingMaskIntoConstraints = false
        swatch.toolTip = "The color being read"
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 16, weight: .semibold)
        valueLabel.isSelectable = true
        valueLabel.maximumNumberOfLines = 2
        valueLabel.lineBreakMode = .byTruncatingTail
        valueLabel.preferredMaxLayoutWidth = 148
        clippedLabel.textColor = .systemOrange
        clippedLabel.font = .systemFont(ofSize: 11, weight: .medium)
        clippedLabel.isHidden = true
        pointerLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        pointerLabel.textColor = .secondaryLabelColor
        apertureValue.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        apertureValue.alignment = .right
        permissionLabel.font = .systemFont(ofSize: 12)
        permissionLabel.textColor = .secondaryLabelColor
        permissionLabel.maximumNumberOfLines = 3
        hintLabel.font = .systemFont(ofSize: 11)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.maximumNumberOfLines = 2
        emptyPaletteLabel.font = .systemFont(ofSize: 12)
        emptyPaletteLabel.textColor = .secondaryLabelColor
        emptyPaletteLabel.alignment = .center
        emptyPaletteLabel.maximumNumberOfLines = 2

        configurePopup(spacePopup, cases: MeterColorSpace.allCases.map { ($0.title, $0.rawValue) }, action: #selector(spaceChanged))
        spacePopup.controlSize = .regular
        spacePopup.toolTip = "Color space for this reading"

        formatControl.segmentCount = ValueFormat.allCases.count
        for (index, title) in ["Decimal", "Hex", "%", "Float"].enumerated() {
            formatControl.setLabel(title, forSegment: index)
        }
        formatControl.trackingMode = .selectOne
        formatControl.segmentStyle = .rounded
        formatControl.controlSize = .small
        formatControl.target = self
        formatControl.action = #selector(formatChanged)
        formatControl.setContentHuggingPriority(.defaultLow, for: .horizontal)

        apertureSlider.minValue = 1
        apertureSlider.maxValue = 32
        apertureSlider.isContinuous = true
        apertureSlider.target = self
        apertureSlider.action = #selector(apertureChanged)
        apertureSlider.toolTip = "How many pixels are averaged. 1 × 1 is the pixel under the pointer."

        configureButton(copyTextButton, title: "Copy Text", action: #selector(copyText), key: "c", modifiers: [.command, .shift], size: .large)
        configureButton(copyImageButton, title: "Copy Image", action: #selector(copyImage), key: "", modifiers: [], size: .large)
        configureButton(saveButton, title: "Save", action: #selector(saveCurrent), key: "s", modifiers: [.command], size: .large)
        configureButton(pickButton, title: "Pick Color", action: #selector(togglePickClicked), key: "", modifiers: [], size: .large)
        pickButton.font = .systemFont(ofSize: 13, weight: .semibold)
        pickButton.setContentHuggingPriority(.init(1), for: .horizontal)
        refreshPickAppearance()
        copyImageButton.font = .systemFont(ofSize: 13, weight: .medium)
        copyImageButton.image = NSImage(systemSymbolName: "photo", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .medium))
        copyImageButton.imagePosition = .imageLeading
        copyImageButton.setContentHuggingPriority(.init(1), for: .horizontal)
        copyTextButton.toolTip = "Copy the reading as text (⇧⌘C)"
        copyImageButton.toolTip = "Copy a \(SwatchImage.side)×\(SwatchImage.side) swatch (⌥⌘C)"
        saveButton.toolTip = "Save the color already under the pointer (⌘S)"
        swatch.onClick = { [weak self] in self?.copyImage() }
        swatch.toolTip = "Click to copy this color as an image"
        copyTextButton.isEnabled = false
        copyImageButton.isEnabled = false
        saveButton.isEnabled = false
        configureCheckbox(lockXButton, action: #selector(lockXChanged), key: "x", modifiers: [.command])
        configureCheckbox(lockYButton, action: #selector(lockYChanged), key: "y", modifiers: [.command])
        configureCheckbox(lockPositionButton, action: #selector(lockPositionChanged), key: "l", modifiers: [.command])
        lockXButton.toolTip = "Hold the horizontal position (⌘X)"
        lockYButton.toolTip = "Hold the vertical position (⌘Y)"
        lockPositionButton.toolTip = "Hold both axes (⌘L)"
        for lock in [lockXButton, lockYButton, lockPositionButton] {
            lock.controlSize = .small
            lock.font = .systemFont(ofSize: 12)
        }

        continuousSwitch.controlSize = .small
        continuousSwitch.target = self
        continuousSwitch.action = #selector(continuousChanged)
        continuousSwitch.setAccessibilityLabel("Follow pointer")
        continuousSwitch.toolTip = "Keep reading the pointer. Turn off to hold the current spot."
        locationSwitch.controlSize = .small
        locationSwitch.target = self
        locationSwitch.action = #selector(mouseLocationChanged)
        locationSwitch.setAccessibilityLabel("Show pointer location")

        magnificationControl.segmentCount = magnifications.count
        for (index, value) in magnifications.enumerated() {
            magnificationControl.setLabel("\(value)×", forSegment: index)
        }
        magnificationControl.trackingMode = .selectOne
        magnificationControl.segmentStyle = .rounded
        magnificationControl.controlSize = .small
        magnificationControl.target = self
        magnificationControl.action = #selector(magnificationChanged)
        magnificationControl.toolTip = "How large each pixel is drawn"

        configureButton(permissionButton, title: "Allow Screen Recording…", action: #selector(allowAccess), key: "", modifiers: [], size: .regular)
        configureButton(clearButton, title: "Clear", action: #selector(clearPalette), key: "", modifiers: [])
        clearButton.isBordered = false
        clearButton.contentTintColor = .secondaryLabelColor
        clearButton.toolTip = "Remove every saved color"
        configureButton(helpButton, title: "Shortcuts…", action: #selector(showHelp(_:)), key: "", modifiers: [])
        helpButton.isBordered = false
        helpButton.contentTintColor = .secondaryLabelColor

        paletteScroll.hasVerticalScroller = true
        paletteScroll.autohidesScrollers = true
        paletteScroll.drawsBackground = false
        paletteScroll.borderType = .noBorder
        paletteScroll.documentView = paletteView
        paletteScroll.translatesAutoresizingMaskIntoConstraints = false
        paletteView.autoresizingMask = [.width]

        let valueColumn = NSStackView()
        valueColumn.orientation = .vertical
        valueColumn.alignment = .leading
        valueColumn.spacing = 6
        valueColumn.detachesHiddenViews = true
        valueColumn.addArrangedSubview(swatch)
        valueColumn.addArrangedSubview(valueLabel)
        for title in ["R", "G", "B"] {
            let (name, value) = channelRow(title)
            channelTitles.append(name)
            channelValues.append(value)
            let row = NSStackView(views: [name, value])
            row.orientation = .horizontal
            row.spacing = 6
            valueColumn.addArrangedSubview(row)
        }
        valueColumn.addArrangedSubview(clippedLabel)
        valueColumn.addArrangedSubview(pointerLabel)
        valueColumn.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let top = NSStackView(views: [loupe, valueColumn])
        top.orientation = .horizontal
        top.alignment = .top
        top.spacing = 14

        let apertureRow = spread("Aperture", apertureValue)
        let zoomRow = labeled("Zoom", magnificationControl)
        let followRow = switchRow("Follow pointer", continuousSwitch)
        let locationRow = switchRow("Show pointer location", locationSwitch)

        let actions = NSStackView(views: [copyTextButton, saveButton])
        actions.orientation = .horizontal
        actions.distribution = .fillEqually
        actions.spacing = 8

        let paletteHeader = NSStackView(views: [sectionTitle("Saved colors"), stretchingSpacer(), clearButton])
        paletteHeader.orientation = .horizontal
        paletteHeader.alignment = .centerY
        paletteHeader.detachesHiddenViews = true

        let locks = NSStackView(views: [lockXButton, lockYButton, lockPositionButton])
        locks.orientation = .horizontal
        locks.distribution = .fillEqually
        locks.spacing = 4

        let sampling = NSStackView(views: [
            sectionTitle("Sampling"),
            apertureRow,
            apertureSlider,
            zoomRow,
            followRow,
            locationRow,
            locks,
        ])
        sampling.orientation = .vertical
        sampling.alignment = .leading
        sampling.spacing = 6

        let pickGroup = NSStackView(views: [copyImageButton, pickButton, hintLabel])
        pickGroup.orientation = .vertical
        pickGroup.alignment = .width
        pickGroup.spacing = 4

        let helpRow = NSStackView(views: [stretchingSpacer(), helpButton])
        helpRow.orientation = .horizontal
        let savedRule = separator()
        let samplingRule = separator()

        let stack = NSStackView(views: [
            top,
            permissionLabel,
            permissionButton,
            spacePopup,
            formatControl,
            actions,
            pickGroup,
            savedRule,
            paletteHeader,
            emptyPaletteLabel,
            paletteScroll,
            caption("Click to copy. Option-click to delete. Drag a swatch into another app."),
            samplingRule,
            sampling,
            helpRow,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.detachesHiddenViews = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        permissionLabel.preferredMaxLayoutWidth = 336
        hintLabel.preferredMaxLayoutWidth = 336
        emptyPaletteLabel.preferredMaxLayoutWidth = 336

        let content = NSView()
        content.addSubview(stack)
        panel.contentView = content
        NSLayoutConstraint.activate([
            loupe.widthAnchor.constraint(equalToConstant: CaptureGeometry.loupePoints),
            loupe.heightAnchor.constraint(equalToConstant: CaptureGeometry.loupePoints),
            swatch.heightAnchor.constraint(equalToConstant: 52),
            swatch.widthAnchor.constraint(equalTo: valueColumn.widthAnchor),
            paletteScroll.heightAnchor.constraint(equalToConstant: 72),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
            stack.widthAnchor.constraint(equalToConstant: 336),
            top.widthAnchor.constraint(equalTo: stack.widthAnchor),
            pickButton.widthAnchor.constraint(equalTo: stack.widthAnchor),
            copyImageButton.widthAnchor.constraint(equalTo: stack.widthAnchor),
            formatControl.widthAnchor.constraint(equalTo: stack.widthAnchor),
            spacePopup.widthAnchor.constraint(equalTo: stack.widthAnchor),
            actions.widthAnchor.constraint(equalTo: stack.widthAnchor),
            pickGroup.widthAnchor.constraint(equalTo: stack.widthAnchor),
            paletteHeader.widthAnchor.constraint(equalTo: stack.widthAnchor),
            sampling.widthAnchor.constraint(equalTo: stack.widthAnchor),
            apertureRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            apertureSlider.widthAnchor.constraint(equalTo: stack.widthAnchor),
            zoomRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            followRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            locationRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            locks.widthAnchor.constraint(equalTo: stack.widthAnchor),
            helpRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            savedRule.widthAnchor.constraint(equalTo: stack.widthAnchor),
            samplingRule.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    private func channelRow(_ title: String) -> (NSTextField, NSTextField) {
        let name = NSTextField(labelWithString: title)
        name.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        name.textColor = .secondaryLabelColor
        name.alignment = .right
        name.widthAnchor.constraint(equalToConstant: 28).isActive = true
        let value = NSTextField(labelWithString: "—")
        value.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        value.isSelectable = true
        value.widthAnchor.constraint(greaterThanOrEqualToConstant: 64).isActive = true
        return (name, value)
    }

    private func sectionTitle(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: 11, weight: .semibold)
        field.textColor = .secondaryLabelColor
        field.alignment = .left
        return field
    }

    private func spread(_ title: String, _ trailing: NSView) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        trailing.setContentHuggingPriority(.required, for: .horizontal)
        let row = NSStackView(views: [label, stretchingSpacer(), trailing])
        row.orientation = .horizontal
        row.alignment = .centerY
        return row
    }

    private func stretchingSpacer() -> NSView {
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return spacer
    }

    private func switchRow(_ title: String, _ toggle: NSSwitch) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13)
        toggle.setContentHuggingPriority(.required, for: .horizontal)
        let row = NSStackView(views: [label, stretchingSpacer(), toggle])
        row.orientation = .horizontal
        row.alignment = .centerY
        return row
    }

    private func labeled(_ title: String, _ control: NSView) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.setContentHuggingPriority(.required, for: .horizontal)
        control.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = NSStackView(views: [label, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        return row
    }

    private func caption(_ text: String) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.textColor = .secondaryLabelColor
        field.font = .systemFont(ofSize: 11)
        field.maximumNumberOfLines = 3
        field.preferredMaxLayoutWidth = 336
        return field
    }

    private func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }

    private func configurePopup(_ popup: NSPopUpButton, cases: [(String, String)], action: Selector) {
        popup.removeAllItems()
        for (title, raw) in cases {
            popup.addItem(withTitle: title)
            popup.lastItem?.representedObject = raw
        }
        popup.target = self
        popup.action = action
        popup.controlSize = .regular
        popup.font = .systemFont(ofSize: 13)
    }

    private func configureButton(
        _ button: NSButton,
        title: String,
        action: Selector,
        key: String,
        modifiers: NSEvent.ModifierFlags,
        size: NSControl.ControlSize = .small
    ) {
        button.title = title
        button.target = self
        button.action = action
        button.bezelStyle = .rounded
        button.controlSize = size
        button.keyEquivalent = key
        button.keyEquivalentModifierMask = modifiers
    }

    private func configureCheckbox(
        _ button: NSButton,
        action: Selector,
        key: String = "",
        modifiers: NSEvent.ModifierFlags = []
    ) {
        button.target = self
        button.action = action
        button.font = .systemFont(ofSize: 12)
        button.keyEquivalent = key
        button.keyEquivalentModifierMask = modifiers
    }
}

private struct Settings {
    var mode: MeterColorSpace
    var format: ValueFormat
    var aperture: Int
    var magnification: Int
    var updateContinuously: Bool
    var showMouseLocation: Bool

    private enum Key {
        static let mode = "mode"
        static let format = "format"
        static let aperture = "aperture"
        static let magnification = "magnification"
        static let continuous = "continuous"
        static let mouse = "mouse"
    }

    static func load() -> Settings {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            Key.mode: MeterColorSpace.sRGB.rawValue,
            Key.format: ValueFormat.hexadecimal.rawValue,
            Key.aperture: 1,
            Key.magnification: 8,
            Key.continuous: true,
            Key.mouse: true,
        ])
        let mode = MeterColorSpace(rawValue: defaults.string(forKey: Key.mode) ?? "") ?? .sRGB
        let format = ValueFormat(rawValue: defaults.string(forKey: Key.format) ?? "") ?? .hexadecimal
        let magnification = defaults.integer(forKey: Key.magnification)
        return Settings(
            mode: mode,
            format: format,
            aperture: max(1, defaults.integer(forKey: Key.aperture)),
            magnification: [1, 2, 4, 8].contains(magnification) ? magnification : 8,
            updateContinuously: defaults.bool(forKey: Key.continuous),
            showMouseLocation: defaults.bool(forKey: Key.mouse)
        )
    }

    func save() {
        let defaults = UserDefaults.standard
        defaults.set(mode.rawValue, forKey: Key.mode)
        defaults.set(format.rawValue, forKey: Key.format)
        defaults.set(aperture, forKey: Key.aperture)
        defaults.set(magnification, forKey: Key.magnification)
        defaults.set(updateContinuously, forKey: Key.continuous)
        defaults.set(showMouseLocation, forKey: Key.mouse)
    }
}

private final class MeterPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class SwatchView: NSView {
    var onClick: () -> Void = {}
    var color: NSColor = .clear {
        didSet { needsDisplay = true }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        onClick()
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 1.5, dy: 1.5)
        color.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8).fill()
        NSColor.black.withAlphaComponent(0.55).setStroke()
        let outer = NSBezierPath(roundedRect: rect.insetBy(dx: -1, dy: -1), xRadius: 9, yRadius: 9)
        outer.lineWidth = 1
        outer.stroke()
        NSColor.white.withAlphaComponent(0.85).setStroke()
        let inner = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
        inner.lineWidth = 1
        inner.stroke()
    }
}
