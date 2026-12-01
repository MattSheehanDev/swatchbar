import Foundation

public struct SavedColor: Codable, Equatable, Identifiable {
    public let id: UUID
    public let savedAt: Date
    /// sRGB components, clamped to 0...1, for drawing the swatch.
    public let red: Double
    public let green: Double
    public let blue: Double
    /// The text Copy Color as Text produced when the color was saved.
    public let text: String
    public let spaceName: String
    public let clipped: Bool

    public init(
        id: UUID = UUID(),
        savedAt: Date = Date(),
        red: Double,
        green: Double,
        blue: Double,
        text: String,
        spaceName: String,
        clipped: Bool
    ) {
        self.id = id
        self.savedAt = savedAt
        self.red = red
        self.green = green
        self.blue = blue
        self.text = text
        self.spaceName = spaceName
        self.clipped = clipped
    }
}

public final class PaletteStore {
    public static let defaultsKey = "palette"
    /// Oldest first. The panel shows these reversed.
    public private(set) var colors: [SavedColor]
    public var onChange: (() -> Void)?

    private let defaults: UserDefaults
    private let key: String
    private let limit: Int

    public init(defaults: UserDefaults = .standard, key: String = PaletteStore.defaultsKey, limit: Int = 500) {
        self.defaults = defaults
        self.key = key
        self.limit = limit
        if let data = defaults.data(forKey: key),
           let stored = try? JSONDecoder().decode([SavedColor].self, from: data) {
            colors = stored
        } else {
            colors = []
        }
    }

    /// Appends a reading. A second save of the same text within a third of a second is ignored,
    /// so one click cannot land twice.
    @discardableResult
    public func add(
        red: Double,
        green: Double,
        blue: Double,
        text: String,
        spaceName: String,
        clipped: Bool,
        now: Date = Date()
    ) -> SavedColor? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let last = colors.last, last.text == text, now.timeIntervalSince(last.savedAt) < 0.35 {
            return nil
        }
        let color = SavedColor(
            savedAt: now,
            red: red,
            green: green,
            blue: blue,
            text: text,
            spaceName: spaceName,
            clipped: clipped
        )
        colors.append(color)
        if colors.count > limit {
            colors.removeFirst(colors.count - limit)
        }
        save()
        onChange?()
        return color
    }

    public func remove(id: UUID) {
        let before = colors.count
        colors.removeAll { $0.id == id }
        guard colors.count != before else { return }
        save()
        onChange?()
    }

    public func clear() {
        guard !colors.isEmpty else { return }
        colors = []
        save()
        onChange?()
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(colors), forKey: key)
    }
}
