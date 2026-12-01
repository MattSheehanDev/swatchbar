import CoreGraphics
import Foundation
import ImageIO

/// A flat sRGB swatch large enough to select after it is pasted.
public enum SwatchImage {
    public static let side = 512

    public static func png(red: Double, green: Double, blue: Double) -> Data? {
        encoded(red: red, green: green, blue: blue, uti: "public.png")
    }

    public static func tiff(red: Double, green: Double, blue: Double) -> Data? {
        encoded(red: red, green: green, blue: blue, uti: "public.tiff")
    }

    private static func encoded(red: Double, green: Double, blue: Double, uti: String) -> Data? {
        guard let image = bitmap(red: red, green: green, blue: blue) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, uti as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    private static func bitmap(red: Double, green: Double, blue: Double) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        guard let context = CGContext(
            data: nil,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        var components = [CGFloat(red), CGFloat(green), CGFloat(blue), 1]
        guard let color = CGColor(colorSpace: space, components: &components) else { return nil }
        context.setFillColor(color)
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        return context.makeImage()
    }
}
