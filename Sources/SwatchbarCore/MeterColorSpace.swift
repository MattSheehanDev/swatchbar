import CoreGraphics
import Foundation

/// Color spaces reported by Digital Color Meter, in the same order as its pop-up.
public enum MeterColorSpace: String, CaseIterable, Codable, Equatable {
    case native
    case nativeEDR
    case nativeEDRLinear
    case sRGB
    case displayP3
    case adobeRGB
    case bt2020
    case lab

    public var title: String {
        switch self {
        case .native: "Display native values"
        case .nativeEDR: "Display native values EDR"
        case .nativeEDRLinear: "Display native values EDR Linear"
        case .sRGB: "Display in sRGB"
        case .displayP3: "Display in P3"
        case .adobeRGB: "Display in Adobe RGB"
        case .bt2020: "Display in BT.2020"
        case .lab: "Display in L*a*b*"
        }
    }

    /// EDR modes keep values outside 0...1. Every other mode clips, matching Digital Color Meter.
    public var preservesExtendedRange: Bool {
        switch self {
        case .nativeEDR, .nativeEDRLinear: true
        default: false
        }
    }

    public var isLab: Bool { self == .lab }

    /// Decimal, hex, percent, and float apply to RGB spaces. L*a*b* is always shown as Lab numbers.
    public var usesValueFormat: Bool { !isLab }

    public var componentLabels: [String] {
        isLab ? ["L*", "a*", "b*"] : ["R", "G", "B"]
    }

    /// Capture HDR so extended-range readings are not already clipped by an SDR screenshot.
    public var wantsExtendedCapture: Bool {
        switch self {
        case .nativeEDR, .nativeEDRLinear: true
        default: false
        }
    }

    func destinationColorSpace(nativeSource: CGColorSpace) -> CGColorSpace {
        switch self {
        case .native, .nativeEDR:
            return nativeSource
        case .nativeEDRLinear:
            return CGColorSpaceCreateExtendedLinearized(nativeSource) ?? nativeSource
        case .sRGB:
            return CGColorSpace(name: CGColorSpace.sRGB) ?? nativeSource
        case .displayP3:
            return CGColorSpace(name: CGColorSpace.displayP3) ?? nativeSource
        case .adobeRGB:
            return CGColorSpace(name: CGColorSpace.adobeRGB1998) ?? nativeSource
        case .bt2020:
            return CGColorSpace(name: CGColorSpace.itur_2020_sRGBGamma) ?? nativeSource
        case .lab:
            return CGColorSpace(name: CGColorSpace.genericLab) ?? nativeSource
        }
    }
}
