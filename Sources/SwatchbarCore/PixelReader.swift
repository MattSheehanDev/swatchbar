import CoreGraphics
import Foundation
import simd

public enum PixelReader {
    /// Components are in the image's own color space, row-major, top to bottom.
    public static func read(_ image: CGImage) -> (grid: PixelGrid, colorSpace: CGColorSpace)? {
        let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)
        guard let space else { return nil }
        if image.bitsPerComponent == 8, let grid = read8Bit(image) {
            return (grid, space)
        }
        guard let grid = readFloat(image, colorSpace: space) else { return nil }
        return (grid, space)
    }

    private static func read8Bit(_ image: CGImage) -> PixelGrid? {
        guard image.bitsPerPixel == 32,
              let data = image.dataProvider?.data,
              let pointer = CFDataGetBytePtr(data) else { return nil }

        let layout = byteLayout(image)
        guard let layout else { return nil }
        let width = image.width
        let height = image.height
        let bytesPerRow = image.bytesPerRow
        var pixels = [SIMD3<Double>]()
        pixels.reserveCapacity(width * height)

        for y in 0..<height {
            let row = pointer.advanced(by: y * bytesPerRow)
            for x in 0..<width {
                let pixel = row.advanced(by: x * 4)
                let red = Double(pixel[layout.red]) / 255
                let green = Double(pixel[layout.green]) / 255
                let blue = Double(pixel[layout.blue]) / 255
                let alpha = layout.alpha.map { Double(pixel[$0]) / 255 } ?? 1
                pixels.append(unpremultiply(red: red, green: green, blue: blue, alpha: alpha, premultiplied: layout.premultiplied))
            }
        }
        return PixelGrid(width: width, height: height, pixels: pixels)
    }

    private struct ByteLayout {
        var red: Int
        var green: Int
        var blue: Int
        var alpha: Int?
        var premultiplied: Bool
    }

    /// Memory order for the 8-bit formats Core Graphics actually produces.
    private static func byteLayout(_ image: CGImage) -> ByteLayout? {
        let alpha = image.alphaInfo
        let order = image.bitmapInfo.intersection(.byteOrderMask)
        let premultiplied = alpha == .premultipliedFirst || alpha == .premultipliedLast

        // Little-endian 32-bit with alpha first is BGRA in memory. That is the screenshot format.
        if order == .byteOrder32Little && (alpha == .premultipliedFirst || alpha == .noneSkipFirst || alpha == .first) {
            return ByteLayout(red: 2, green: 1, blue: 0, alpha: alpha == .noneSkipFirst ? nil : 3, premultiplied: premultiplied)
        }
        if order == .byteOrder32Big && (alpha == .premultipliedLast || alpha == .noneSkipLast || alpha == .last) {
            return ByteLayout(red: 0, green: 1, blue: 2, alpha: alpha == .noneSkipLast ? nil : 3, premultiplied: premultiplied)
        }
        if order == [] && (alpha == .premultipliedLast || alpha == .noneSkipLast || alpha == .last) {
            return ByteLayout(red: 0, green: 1, blue: 2, alpha: alpha == .noneSkipLast ? nil : 3, premultiplied: premultiplied)
        }
        return nil
    }

    private static func readFloat(_ image: CGImage, colorSpace: CGColorSpace) -> PixelGrid? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var data = [Float](repeating: 0, count: width * height * 4)
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue
            | CGBitmapInfo.floatComponents.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(
            data: &data,
            width: width,
            height: height,
            bitsPerComponent: 32,
            bytesPerRow: width * 4 * MemoryLayout<Float>.size,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var pixels = [SIMD3<Double>]()
        pixels.reserveCapacity(width * height)
        // A bitmap context's first row is the bottom of the image.
        for y in (0..<height).reversed() {
            for x in 0..<width {
                let index = (y * width + x) * 4
                let alpha = Double(data[index + 3])
                pixels.append(unpremultiply(
                    red: Double(data[index]),
                    green: Double(data[index + 1]),
                    blue: Double(data[index + 2]),
                    alpha: alpha,
                    premultiplied: true
                ))
            }
        }
        return PixelGrid(width: width, height: height, pixels: pixels)
    }

    private static func unpremultiply(
        red: Double,
        green: Double,
        blue: Double,
        alpha: Double,
        premultiplied: Bool
    ) -> SIMD3<Double> {
        guard premultiplied, alpha > 0.001, alpha < 0.999 else {
            return SIMD3(red, green, blue)
        }
        return SIMD3(red / alpha, green / alpha, blue / alpha)
    }
}
