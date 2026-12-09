import SwiftUI
import TacitoCore

struct LiveThinkingCard: View {
    let mode: LiveMode
    let question: String?
    let seconds: Double

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(question.map { L10n.text("“%@”", $0) } ?? mode.title).font(.text(14, .semibold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(2)
                    Text(L10n.text("up to %@", WindowRules.duration(seconds))).font(.text(12)).monospacedDigit()
                        .foregroundStyle(Color.secondary)
                }
                HStack(spacing: 9) {
                    Bars(height: 11, width: 2)
                    Text(L10n.text("Thinking…")).font(.text(13, .semibold)).foregroundStyle(Color.ink)
                }
                .padding(.top, 10)
                ForEach([0.92, 0.78, 0.55], id: \.self) { fraction in
                    GeometryReader { geometry in
                        RoundedRectangle(cornerRadius: 5).fill(Color.muted)
                            .frame(width: geometry.size.width * fraction, height: 10)
                    }
                    .frame(height: 10).padding(.top, 9)
                }
                Rectangle().fill(Color.border).frame(height: 1).padding(.top, 14)
                Text(L10n.text("Usually takes less than 30 s")).font(.text(12)).foregroundStyle(Color.secondary)
                    .padding(.top, 8)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
