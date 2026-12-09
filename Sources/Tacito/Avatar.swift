import SwiftUI
import TacitoCore

struct Avatar: View {
    let name: String
    var large = false

    var body: some View {
        Text(People.initials(name))
            .font(.system(size: large ? 17 : 11, weight: .semibold))
            .foregroundStyle(Color.ink)
            .frame(width: large ? 52 : 28, height: large ? 52 : 28)
            .background(Circle().fill(Color(nsColor: NSColor(hex: 0xECEDF2))))
            .accessibilityHidden(true)
    }
}
