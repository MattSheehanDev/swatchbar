import CoreGraphics
import Foundation

/// Where the aperture sits, after Lock X, Lock Y, and Lock Position.
public enum SamplePoint {
    public static func resolve(mouse: CGPoint, lockX: CGFloat?, lockY: CGFloat?) -> CGPoint {
        CGPoint(x: lockX ?? mouse.x, y: lockY ?? mouse.y)
    }
}

/// ScreenCaptureKit rectangles are in points, origin at the top-left of the primary display, y growing downward.
public enum CaptureGeometry {
    public static let loupePoints: CGFloat = 168

    /// Device pixels shown in the loupe. Odd, so one pixel sits under the pointer.
    public static func sourcePixelCount(scale: CGFloat, magnification: Int) -> Int {
        let mag = CGFloat(max(magnification, 1))
        let safeScale = max(scale, 1)
        var count = Int((loupePoints * safeScale / mag).rounded())
        if count < 1 { count = 1 }
        if count.isMultiple(of: 2) { count += 1 }
        return count
    }

    public static func rect(
        samplePoint: CGPoint,
        sourcePixels: Int,
        scale: CGFloat,
        primaryHeight: CGFloat
    ) -> CGRect {
        let points = CGFloat(max(sourcePixels, 1)) / max(scale, 1)
        let x = samplePoint.x - points / 2
        let y = primaryHeight - samplePoint.y - points / 2
        return CGRect(x: x, y: y, width: points, height: points)
    }
}
