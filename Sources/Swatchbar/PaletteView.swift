import AppKit
import SwatchbarCore

/// Swatches, newest first. Click copies, Option-click deletes, drag offers the color to other apps.
final class PaletteView: NSView, NSDraggingSource {
    var colors: [SavedColor] = [] {
        didSet { needsDisplay = true }
    }
    var onCopy: (SavedColor) -> Void = { _ in }
    var onDelete: (SavedColor) -> Void = { _ in }

    private let cell: CGFloat = 32
    private let gap: CGFloat = 8
    private var hovered: Int?

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let columns = columnCount()
        for (index, color) in colors.enumerated() {
            let rect = rect(for: index, columns: columns)
            let swatch = NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
            swatch.setFill()
            let chip = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
            chip.fill()
            if hovered == index {
                NSColor.white.withAlphaComponent(0.22).setFill()
                chip.fill()
            }
            NSColor.black.withAlphaComponent(0.55).setStroke()
            chip.lineWidth = 2
            chip.stroke()
            NSColor.white.withAlphaComponent(0.85).setStroke()
            chip.lineWidth = 1
            chip.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard let index = index(at: local) else { return }
        let color = colors[index]
        let start = event.locationInWindow
        let option = event.modifierFlags.contains(.option)

        while true {
            guard let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) else { return }
            if next.type == .leftMouseUp {
                if option {
                    onDelete(color)
                } else {
                    onCopy(color)
                }
                return
            }
            let distance = hypot(next.locationInWindow.x - start.x, next.locationInWindow.y - start.y)
            if distance > 3 {
                drag(color, event: next)
                return
            }
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard let index = index(at: local) else { return }
        let color = colors[index]
        let menu = NSMenu()
        let copy = NSMenuItem(title: "Copy \(color.text)", action: #selector(copyFromMenu(_:)), keyEquivalent: "")
        copy.target = self
        copy.representedObject = color.id
        menu.addItem(copy)
        let delete = NSMenuItem(title: "Delete", action: #selector(deleteFromMenu(_:)), keyEquivalent: "")
        delete.target = self
        delete.representedObject = color.id
        menu.addItem(delete)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func mouseMoved(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        let next = index(at: local)
        if next != hovered {
            hovered = next
            needsDisplay = true
        }
        if let next {
            let color = colors[next]
            toolTip = color.clipped ? "\(color.spaceName)  \(color.text)  (clipped)" : "\(color.spaceName)  \(color.text)"
        } else {
            toolTip = nil
        }
    }

    override func mouseExited(with event: NSEvent) {
        hovered = nil
        toolTip = nil
        needsDisplay = true
    }

    func preferredHeight(forWidth width: CGFloat) -> CGFloat {
        let columns = max(1, Int((width + gap) / (cell + gap)))
        guard !colors.isEmpty else { return 1 }
        let rows = Int(ceil(Double(colors.count) / Double(columns)))
        return CGFloat(rows) * cell + CGFloat(rows - 1) * gap
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }

    @objc private func copyFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let color = colors.first(where: { $0.id == id }) else { return }
        onCopy(color)
    }

    @objc private func deleteFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let color = colors.first(where: { $0.id == id }) else { return }
        onDelete(color)
    }

    private func drag(_ color: SavedColor, event: NSEvent) {
        let nsColor = NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
        let item = NSDraggingItem(pasteboardWriter: nsColor)
        let frame = NSRect(origin: .zero, size: NSSize(width: cell, height: cell))
        item.setDraggingFrame(frame, contents: swatchImage(nsColor))
        beginDraggingSession(with: [item], event: event, source: self)
    }

    private func swatchImage(_ color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: cell, height: cell))
        image.lockFocus()
        color.setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: cell, height: cell), xRadius: 4, yRadius: 4).fill()
        image.unlockFocus()
        return image
    }

    private func columnCount() -> Int {
        max(1, Int((max(bounds.width, 1) + gap) / (cell + gap)))
    }

    private func rect(for index: Int, columns: Int) -> NSRect {
        let column = index % columns
        let row = index / columns
        return NSRect(
            x: CGFloat(column) * (cell + gap),
            y: CGFloat(row) * (cell + gap),
            width: cell,
            height: cell
        )
    }

    private func index(at point: NSPoint) -> Int? {
        let columns = columnCount()
        let column = Int(point.x / (cell + gap))
        let row = Int(point.y / (cell + gap))
        guard column >= 0, row >= 0, column < columns else { return nil }
        let rect = rect(for: row * columns + column, columns: columns)
        guard rect.contains(point) else { return nil }
        let index = row * columns + column
        return colors.indices.contains(index) ? index : nil
    }
}
