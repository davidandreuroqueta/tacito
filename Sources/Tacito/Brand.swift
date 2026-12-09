import AppKit
import SwiftUI

enum Brand {
    static let ink = NSColor(hex: 0x16161D)
    static let secondary = NSColor(hex: 0x6B6B78)
    static let background = NSColor(hex: 0xF6F6FA)
    static let card = NSColor.white
    static let muted = NSColor(hex: 0xEEEEF3)
    static let border = NSColor(hex: 0xE8E8EF)
    static let pink = NSColor(hex: 0xFF2D55)
    static let pinkText = NSColor(hex: 0xD81F4A)
    static let soft = NSColor(hex: 0xFFF0F2)
    static let pulseTo = NSColor(hex: 0xE8961E)
    static let error = NSColor(hex: 0xDC2626)

    enum Radius {
        static let panel: CGFloat = 22, card: CGFloat = 18, button: CGFloat = 14, tab: CGFloat = 10
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    static let ink = Color(nsColor: Brand.ink)
    static let secondary = Color(nsColor: Brand.secondary)
    static let background = Color(nsColor: Brand.background)
    static let muted = Color(nsColor: Brand.muted)
    static let border = Color(nsColor: Brand.border)
    static let pink = Color(nsColor: Brand.pink)
    static let pinkText = Color(nsColor: Brand.pinkText)
    static let soft = Color(nsColor: Brand.soft)
    static let brandError = Color(nsColor: Brand.error)
}

extension Font {
    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }
    static let label = Font.system(size: 11, weight: .semibold)
}
