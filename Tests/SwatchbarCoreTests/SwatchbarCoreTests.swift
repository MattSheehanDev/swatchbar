import CoreGraphics
import Foundation
import ImageIO
import simd
import Testing
import SwatchbarCore

struct CaptureGeometryTests {
    @Test func centersAnOddPixelSquareOnThePointer() {
        let rect = CaptureGeometry.rect(
            samplePoint: CGPoint(x: 100, y: 100),
            sourcePixels: 21,
            scale: 2,
            primaryHeight: 1000
        )
        #expect(rect.width == 10.5)
        #expect(rect.height == 10.5)
        #expect(rect.minX == 100 - 5.25)
        #expect(rect.minY == 1000 - 100 - 5.25)
    }

    @Test func sourcePixelCountStaysOdd() {
        #expect(CaptureGeometry.sourcePixelCount(scale: 2, magnification: 8) % 2 == 1)
        #expect(CaptureGeometry.sourcePixelCount(scale: 2, magnification: 1) > CaptureGeometry.sourcePixelCount(scale: 2, magnification: 8))
        #expect(CaptureGeometry.sourcePixelCount(scale: 1, magnification: 8) >= 1)
    }

    @Test func locksReplaceOnlyTheRequestedAxis() {
        let mouse = CGPoint(x: 10, y: 20)
        #expect(SamplePoint.resolve(mouse: mouse, lockX: 5, lockY: nil) == CGPoint(x: 5, y: 20))
        #expect(SamplePoint.resolve(mouse: mouse, lockX: nil, lockY: 7) == CGPoint(x: 10, y: 7))
        #expect(SamplePoint.resolve(mouse: mouse, lockX: 1, lockY: 2) == CGPoint(x: 1, y: 2))
        #expect(SamplePoint.resolve(mouse: mouse, lockX: nil, lockY: nil) == mouse)
    }
}

struct PixelGridTests {
    @Test func apertureOfOneIsTheCenterPixel() {
        let grid = PixelGrid(width: 3, height: 3, pixels: [
            SIMD3(0, 0, 0), SIMD3(0, 0, 0), SIMD3(0, 0, 0),
            SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 0, 0),
            SIMD3(0, 0, 0), SIMD3(0, 0, 0), SIMD3(0, 0, 0),
        ])
        let average = grid.average(aperture: 1)
        #expect(average == SIMD3(1, 0, 0))
    }

    @Test func largerApertureAveragesEveryPixelInsideIt() {
        let grid = PixelGrid(width: 3, height: 3, pixels: Array(repeating: SIMD3(0, 0, 0), count: 9))
        var pixels = grid.pixels
        pixels[4] = SIMD3(1, 1, 1)
        let sampled = PixelGrid(width: 3, height: 3, pixels: pixels)
        let average = sampled.average(aperture: 3)
        #expect(average == SIMD3(repeating: 1.0 / 9.0))
    }

    @Test func apertureClampsToTheGrid() {
        let bounds = PixelGrid.apertureBounds(width: 5, height: 5, aperture: 99)
        #expect(bounds?.side == 5)
        #expect(bounds?.x == 0)
        #expect(bounds?.y == 0)
    }
}

struct ColorMathTests {
    private var sRGB: CGColorSpace { CGColorSpace(name: CGColorSpace.sRGB)! }

    @Test func hexadecimalOfPureRed() {
        let reading = ColorMath.reading(average: SIMD3(1, 0, 0), source: sRGB, mode: .sRGB, format: .hexadecimal)
        #expect(reading.text == "#FF0000")
        #expect(reading.formatted == ["FF", "00", "00"])
        #expect(!reading.clipped)
    }

    @Test func decimalRoundsTheByte() {
        let reading = ColorMath.reading(average: SIMD3(0.5, 0, 1), source: sRGB, mode: .sRGB, format: .decimal)
        #expect(reading.formatted == ["128", "0", "255"])
        #expect(reading.text == "128 0 255")
    }

    @Test func percentageAndFloatTrimTrailingZeros() {
        let reading = ColorMath.reading(average: SIMD3(1, 0.5, 0), source: sRGB, mode: .sRGB, format: .percentage)
        #expect(reading.text == "100% 50% 0%")
        let float = ColorMath.reading(average: SIMD3(1, 0.5, 0), source: sRGB, mode: .sRGB, format: .float)
        #expect(float.text == "1 0.5 0")
    }

    @Test func extendedValuesStayInEDRModesAndClipInSDRModes() {
        let edr = ColorMath.reading(average: SIMD3(1.5, 0, 0), source: sRGB, mode: .nativeEDR, format: .float)
        #expect(!edr.clipped)
        #expect(abs(edr.components.x - 1.5) < 0.001)

        let srgb = ColorMath.reading(average: SIMD3(1.5, 0, 0), source: sRGB, mode: .sRGB, format: .float)
        #expect(srgb.clipped)
        #expect(srgb.components.x == 1)
    }

    @Test func displayP3GreenClipsInSRGB() {
        let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
        let reading = ColorMath.reading(average: SIMD3(0, 1, 0), source: p3, mode: .sRGB, format: .float)
        #expect(reading.clipped)
    }

    @Test func whiteAndBlackLandOnLabAxes() {
        let white = ColorMath.reading(average: SIMD3(1, 1, 1), source: sRGB, mode: .lab, format: .decimal)
        #expect(abs(white.components.x - 100) < 0.05)
        #expect(abs(white.components.y) < 0.05)
        #expect(abs(white.components.z) < 0.05)
        #expect(white.labels == ["L*", "a*", "b*"])

        let black = ColorMath.reading(average: SIMD3(0, 0, 0), source: sRGB, mode: .lab, format: .decimal)
        #expect(abs(black.components.x) < 0.05)
        #expect(abs(black.components.y) < 0.05)
        #expect(abs(black.components.z) < 0.05)
    }

    @Test func sRGBRedHasTheUsualLabCoordinates() {
        // Generic Lab is D50, so these sit near the published D65 figures rather than on them.
        let red = ColorMath.reading(average: SIMD3(1, 0, 0), source: sRGB, mode: .lab, format: .decimal)
        #expect(abs(red.components.x - 53.24) < 4)
        #expect(abs(red.components.y - 80.09) < 4)
        #expect(abs(red.components.z - 67.20) < 4)
        #expect(red.components.y > 0)
        #expect(red.components.z > 0)
    }

    @Test func linearizingMidGrayUsesTheSRGBTransfer() {
        let reading = ColorMath.reading(average: SIMD3(repeating: 0.5), source: sRGB, mode: .nativeEDRLinear, format: .float)
        #expect(abs(reading.components.x - 0.214) < 0.02)
        #expect(abs(reading.components.y - 0.214) < 0.02)
        #expect(abs(reading.components.z - 0.214) < 0.02)
    }
}

struct PixelReaderTests {
    @Test func readsAnEightBitSRGBImage() throws {
        let image = try #require(solidImage(red: 255, green: 128, blue: 0))
        let decoded = try #require(PixelReader.read(image))
        #expect(decoded.grid.width == 3)
        #expect(decoded.grid.height == 3)
        let average = try #require(decoded.grid.average(aperture: 3))
        #expect(abs(average.x - 1) < 0.01)
        #expect(abs(average.y - 128.0 / 255.0) < 0.01)
        #expect(abs(average.z) < 0.01)
    }

    private func solidImage(red: UInt8, green: UInt8, blue: UInt8) -> CGImage? {
        let width = 3
        let height = 3
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for pixel in 0..<(width * height) {
            bytes[pixel * 4] = red
            bytes[pixel * 4 + 1] = green
            bytes[pixel * 4 + 2] = blue
            bytes[pixel * 4 + 3] = 255
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        return context?.makeImage()
    }
}

struct PaletteStoreTests {
    private func freshStore() -> (PaletteStore, UserDefaults, String) {
        let suite = "SwatchbarTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (PaletteStore(defaults: defaults), defaults, suite)
    }

    @Test func addPersistsAndIgnoresADoubleClick() {
        let (store, defaults, suite) = freshStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(store.add(red: 1, green: 0, blue: 0, text: "#FF0000", spaceName: "Display in sRGB", clipped: false, now: now) != nil)
        #expect(store.add(red: 1, green: 0, blue: 0, text: "#FF0000", spaceName: "Display in sRGB", clipped: false, now: now.addingTimeInterval(0.1)) == nil)
        #expect(store.colors.count == 1)

        let later = store.add(red: 0, green: 1, blue: 0, text: "#00FF00", spaceName: "Display in sRGB", clipped: false, now: now.addingTimeInterval(2))
        #expect(later != nil)
        let reloaded = PaletteStore(defaults: defaults)
        #expect(reloaded.colors.map(\.text) == ["#FF0000", "#00FF00"])
    }

    @Test func removeAndClear() {
        let (store, defaults, suite) = freshStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let saved = store.add(red: 0, green: 0, blue: 1, text: "#0000FF", spaceName: "Display in sRGB", clipped: false)
        store.remove(id: saved!.id)
        #expect(store.colors.isEmpty)
        _ = store.add(red: 0, green: 0, blue: 1, text: "#0000FF", spaceName: "Display in sRGB", clipped: false, now: Date(timeIntervalSince1970: 10))
        store.clear()
        #expect(store.colors.isEmpty)
        #expect(PaletteStore(defaults: defaults).colors.isEmpty)
    }
}

struct SwatchImageTests {
    @Test func pngIsASolidSquare() throws {
        let side = SwatchImage.side
        let data = try #require(SwatchImage.png(red: 1, green: 0, blue: 0))
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            Issue.record("PNG did not decode")
            return
        }
        #expect(image.width == side)
        #expect(image.height == side)
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            Issue.record("No context")
            return
        }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        let pixel = ((side / 2) * side + side / 2) * 4
        #expect(pixels[pixel] == 255)
        #expect(pixels[pixel + 1] == 0)
        #expect(pixels[pixel + 2] == 0)
        #expect(pixels[pixel + 3] == 255)
    }
}
