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
    static let sidebar = NSColor(hex: 0xF7F7F8)
    static let hairline = NSColor(hex: 0xECECEF)
    static let chip = NSColor(hex: 0xF3F3F5)
    static let selection = NSColor(hex: 0xEBEBEE)
    static let speakers: [NSColor] = [
        NSColor(hex: 0xFF2D55), NSColor(hex: 0x7C9A3E), NSColor(hex: 0x8E8CB8), NSColor(hex: 0xE0A84E),
        NSColor(hex: 0x4F9BD9), NSColor(hex: 0xC07AB8),
    ]

    enum Radius {
        static let panel: CGFloat = 22, card: CGFloat = 18, button: CGFloat = 14, tab: CGFloat = 10
        static let workspace: CGFloat = 12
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
    static let sidebar = Color(nsColor: Brand.sidebar)
    static let hairline = Color(nsColor: Brand.hairline)
    static let chip = Color(nsColor: Brand.chip)
    static let selection = Color(nsColor: Brand.selection)
    static func speaker(_ index: Int) -> Color { Color(nsColor: Brand.speakers[index % Brand.speakers.count]) }
}

extension Font {
    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }
    static let label = Font.system(size: 11, weight: .semibold)
}
