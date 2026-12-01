import CoreGraphics
import Foundation
import simd

public struct Reading: Equatable {
    public var mode: MeterColorSpace
    public var format: ValueFormat
    public var components: SIMD3<Double>
    public var labels: [String]
    public var formatted: [String]
    /// Exact string placed on the pasteboard by Copy Color as Text.
    public var text: String
    public var clipped: Bool
    /// sRGB 0...1 for swatches and Copy Color as Image. Extended values are clamped.
    public var sRGB: SIMD3<Double>
}

public enum ColorMath {
    private static let clipTolerance = 0.001

    public static func reading(
        average: SIMD3<Double>,
        source: CGColorSpace,
        mode: MeterColorSpace,
        format: ValueFormat
    ) -> Reading {
        let converted = convert(average, from: source, to: mode.destinationColorSpace(nativeSource: source))
        let display: SIMD3<Double>
        var clipped = false

        if mode.preservesExtendedRange {
            display = converted
        } else if mode.isLab {
            if isOutsideUnit(average) { clipped = true }
            let clampedSource = clamp01(average)
            display = convert(clampedSource, from: source, to: mode.destinationColorSpace(nativeSource: source))
        } else if isOutsideUnit(converted) {
            clipped = true
            display = clamp01(converted)
        } else {
            display = clamp01(converted)
        }

        let sRGBSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? source
        let sRGB = clamp01(convert(mode.isLab && clipped ? clamp01(average) : average, from: source, to: sRGBSpace))

        let presented = present(display, mode: mode, format: format)
        if presented.formatClipped { clipped = true }

        return Reading(
            mode: mode,
            format: format,
            components: display,
            labels: mode.componentLabels,
            formatted: presented.parts,
            text: presented.text,
            clipped: clipped,
            sRGB: sRGB
        )
    }

    static func convert(_ value: SIMD3<Double>, from source: CGColorSpace, to destination: CGColorSpace) -> SIMD3<Double> {
        if CFEqual(source, destination) { return value }
        let components = [CGFloat(value.x), CGFloat(value.y), CGFloat(value.z), 1]
        guard let color = CGColor(colorSpace: source, components: components) else { return value }
        // Lab components are L* 0...100 and signed a*/b*, not 0...1, so they must not be
        // reinterpreted through an extended RGB range.
        let target = destination.model == .lab
            ? destination
            : (CGColorSpaceCreateExtended(destination) ?? destination)
        guard let converted = color.converted(to: target, intent: .relativeColorimetric, options: nil),
              let out = converted.components, out.count >= 3 else {
            return value
        }
        return SIMD3(Double(out[0]), Double(out[1]), Double(out[2]))
    }

    private static func present(
        _ components: SIMD3<Double>,
        mode: MeterColorSpace,
        format: ValueFormat
    ) -> (parts: [String], text: String, formatClipped: Bool) {
        if mode.isLab {
            let parts = [components.x, components.y, components.z].map { trim($0, decimals: 2) }
            return (parts, parts.joined(separator: " "), false)
        }

        switch format {
        case .decimal:
            let parts = [components.x, components.y, components.z].map { decimal($0) }
            return (parts, parts.joined(separator: " "), false)
        case .hexadecimal:
            let channels = [components.x, components.y, components.z].map { hexChannel($0) }
            let clipped = channels.contains { $0.clipped }
            let parts = channels.map(\.text)
            let text = "#" + parts.joined()
            return (parts, text, clipped)
        case .percentage:
            let parts = [components.x, components.y, components.z].map { trim($0 * 100, decimals: 1) + "%" }
            return (parts, parts.joined(separator: " "), false)
        case .float:
            let parts = [components.x, components.y, components.z].map { trim($0, decimals: 4) }
            return (parts, parts.joined(separator: " "), false)
        }
    }

    private static func decimal(_ component: Double) -> String {
        String(Int((component * 255).rounded()))
    }

    private static func hexChannel(_ component: Double) -> (text: String, clipped: Bool) {
        let scaled = (component * 255).rounded()
        let clipped = scaled < -clipTolerance || scaled > 255 + clipTolerance
        let byte = UInt8(clamping: Int(scaled))
        return (String(format: "%02X", byte), clipped)
    }

    static func trim(_ value: Double, decimals: Int) -> String {
        guard value.isFinite else { return "—" }
        let formatted = String(format: "%.\(decimals)f", value)
        guard formatted.contains(".") else { return formatted }
        var trimmed = formatted
        while trimmed.last == "0" { trimmed.removeLast() }
        if trimmed.last == "." { trimmed.removeLast() }
        if trimmed == "-0" { return "0" }
        return trimmed
    }

    private static func isOutsideUnit(_ value: SIMD3<Double>) -> Bool {
        value.x < -clipTolerance || value.x > 1 + clipTolerance
            || value.y < -clipTolerance || value.y > 1 + clipTolerance
            || value.z < -clipTolerance || value.z > 1 + clipTolerance
    }

    private static func clamp01(_ value: SIMD3<Double>) -> SIMD3<Double> {
        SIMD3(
            min(max(value.x, 0), 1),
            min(max(value.y, 0), 1),
            min(max(value.z, 0), 1)
        )
    }
}
