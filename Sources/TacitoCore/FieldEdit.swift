import Foundation

public struct FieldEdit: Equatable, Sendable {
    public var text: String
    private var known: String
    private let keepsSpaces: Bool

    public init(_ value: String = "", keepsSpaces: Bool = false) {
        text = value
        known = value
        self.keepsSpaces = keepsSpaces
    }

    public mutating func show(_ value: String) {
        guard value != known else { return }
        text = value
        known = value
    }

    public mutating func leave() -> String? { take(unless: known) }

    public mutating func submit(over saved: String) -> String? { take(unless: saved) }

    public mutating func clear() { self = FieldEdit("", keepsSpaces: keepsSpaces) }

    private mutating func take(unless same: String) -> String? {
        if !keepsSpaces { text = text.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard text != same else { return nil }
        known = text
        return text
    }
}
