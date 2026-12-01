import AppKit
import SwatchbarCore

/// Nearest-neighbor magnification of the captured pixels, with the aperture outlined.
final class LoupeView: NSView {
    var image: CGImage?
    var aperture: (x: Int, y: Int, side: Int)?
    var pixelWidth: Int = 1
    var pixelHeight: Int = 1

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let rounded = NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10)
        rounded.addClip()
        NSColor.black.setFill()
        bounds.fill()
        guard let image, pixelWidth > 0, pixelHeight > 0 else {
            NSColor.separatorColor.setStroke()
            rounded.lineWidth = 1
            rounded.stroke()
            return
        }

        let magnified = NSImage(cgImage: image, size: bounds.size)
        magnified.draw(
            in: bounds,
            from: .zero,
            operation: .copy,
            fraction: 1,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.none.rawValue]
        )

        guard let aperture else { return }
        let cellWidth = bounds.width / CGFloat(pixelWidth)
        let cellHeight = bounds.height / CGFloat(pixelHeight)
        let rect = NSRect(
            x: CGFloat(aperture.x) * cellWidth,
            y: CGFloat(aperture.y) * cellHeight,
            width: CGFloat(aperture.side) * cellWidth,
            height: CGFloat(aperture.side) * cellHeight
        ).insetBy(dx: 0.5, dy: 0.5)

        NSColor.black.setStroke()
        let outer = NSBezierPath(rect: rect.insetBy(dx: -1, dy: -1))
        outer.lineWidth = 1
        outer.stroke()
        NSColor.white.setStroke()
        let inner = NSBezierPath(rect: rect)
        inner.lineWidth = 1
        inner.stroke()

        NSColor.separatorColor.setStroke()
        rounded.lineWidth = 1
        rounded.stroke()
    }
}
