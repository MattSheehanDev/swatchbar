import AppKit

/// A clear window over one display. The click lands here, so the app underneath never sees it.
final class PickShield: NSPanel {
    var onClick: ((CGPoint) -> Void)?
    var onCancel: (() -> Void)?

    init(frame: NSRect) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = false
        animationBehavior = .none
        sharingType = .none
        let catcher = PickCatcher()
        catcher.frame = NSRect(origin: .zero, size: frame.size)
        catcher.autoresizingMask = [.width, .height]
        contentView = catcher
        setFrame(frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    fileprivate func clicked() {
        onClick?(NSEvent.mouseLocation)
    }

    fileprivate func cancelled() {
        onCancel?()
    }
}

private final class PickCatcher: NSView {
    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func mouseDown(with event: NSEvent) {
        (window as? PickShield)?.clicked()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            (window as? PickShield)?.cancelled()
        } else {
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        (window as? PickShield)?.cancelled()
    }
}
