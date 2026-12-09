import SwiftUI
import TacitoCore

struct ProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.ink.opacity(0.09))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [.pink, Color(nsColor: Brand.pulseTo)], startPoint: .leading, endPoint: .trailing)
                    )
                    .frame(width: max(0, geometry.size.width * min(1, value)))
            }
        }
        .frame(height: 3)
        .accessibilityElement()
        .accessibilityLabel(L10n.text("Event time"))
        .accessibilityValue(L10n.text("%lld %%", Int((value * 100).rounded())))
    }
}
