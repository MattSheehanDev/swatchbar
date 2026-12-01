import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

public enum SamplerError: Error, Equatable {
    case permissionDenied
    case noDisplay
    case noImage
}

public struct CapturedFrame {
    public var grid: PixelGrid
    public var colorSpace: CGColorSpace
    public var image: CGImage
}

@MainActor
public final class ScreenSampler {
    public init() {}

    public func capture(at cocoaPoint: CGPoint, sourcePixels: Int, extended: Bool) async throws -> CapturedFrame {
        guard CGPreflightScreenCaptureAccess() else { throw SamplerError.permissionDenied }
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(cocoaPoint) }) else {
            throw SamplerError.noDisplay
        }
        let primary = NSScreen.screens.first { $0.frame.origin == .zero } ?? screen
        let rect = CaptureGeometry.rect(
            samplePoint: cocoaPoint,
            sourcePixels: sourcePixels,
            scale: screen.backingScaleFactor,
            primaryHeight: primary.frame.height
        )

        let configuration = SCScreenshotConfiguration()
        configuration.showsCursor = false
        configuration.dynamicRange = extended ? .hdr : .sdr
        configuration.displayIntent = .local
        configuration.width = sourcePixels
        configuration.height = sourcePixels
        configuration.ignoreShadows = true

        let output: SCScreenshotOutput
        do {
            output = try await SCScreenshotManager.captureScreenshot(rect: rect, configuration: configuration)
        } catch let error as NSError where error.domain == SCStreamErrorDomain && error.code == SCStreamError.userDeclined.rawValue {
            throw SamplerError.permissionDenied
        }

        let image = (extended ? output.hdrImage : nil) ?? output.sdrImage
        guard let image, let decoded = PixelReader.read(image) else { throw SamplerError.noImage }
        return CapturedFrame(grid: decoded.grid, colorSpace: decoded.colorSpace, image: image)
    }
}
