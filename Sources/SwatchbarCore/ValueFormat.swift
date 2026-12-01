import Foundation

/// View > Display Values in Digital Color Meter.
public enum ValueFormat: String, CaseIterable, Codable, Equatable {
    case decimal
    case hexadecimal
    case percentage
    case float

    public var title: String {
        switch self {
        case .decimal: "as Decimal"
        case .hexadecimal: "as Hexadecimal"
        case .percentage: "as Percentage"
        case .float: "as Float"
        }
    }
}
