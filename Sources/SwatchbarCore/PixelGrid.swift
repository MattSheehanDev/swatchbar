import simd

/// Device pixels in a square capture, row-major from top to bottom.
public struct PixelGrid: Equatable {
    public var width: Int
    public var height: Int
    public var pixels: [SIMD3<Double>]

    public init(width: Int, height: Int, pixels: [SIMD3<Double>]) {
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    /// Square sample centered on the middle pixel. The size is clamped to the grid.
    /// An even size keeps the middle pixel as the square's minimum corner.
    public static func apertureBounds(width: Int, height: Int, aperture: Int) -> (x: Int, y: Int, side: Int)? {
        guard width > 0, height > 0 else { return nil }
        let side = min(max(aperture, 1), min(width, height))
        var x = width / 2 - (side - 1) / 2
        var y = height / 2 - (side - 1) / 2
        if x < 0 { x = 0 }
        if y < 0 { y = 0 }
        if x + side > width { x = width - side }
        if y + side > height { y = height - side }
        return (x, y, side)
    }

    /// Arithmetic mean of the encoded components inside the aperture.
    /// Digital Color Meter averages the pixel values themselves, not linear light.
    public func average(aperture: Int) -> SIMD3<Double>? {
        guard pixels.count == width * height,
              let bounds = Self.apertureBounds(width: width, height: height, aperture: aperture) else {
            return nil
        }
        var sum = SIMD3<Double>.zero
        var count = 0
        for y in bounds.y..<(bounds.y + bounds.side) {
            for x in bounds.x..<(bounds.x + bounds.side) {
                sum += pixels[y * width + x]
                count += 1
            }
        }
        guard count > 0 else { return nil }
        return sum / Double(count)
    }
}
