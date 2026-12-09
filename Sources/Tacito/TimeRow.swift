import SwiftUI
import TacitoCore

struct TimeRow: View {
    @ObservedObject var model: PanelModel
    let timing: EventTiming

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                (Text(timing.remainingText(model.now)).font(.text(12.5, .semibold)).foregroundColor(.ink)
                    + Text(L10n.text(" · ends at %@", timing.end.formatted(date: .omitted, time: .shortened))).font(
                        .text(12.5)
                    ).foregroundColor(.secondary))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if model.goalsNotice {
                    Button {
                        model.tab = .before
                    } label: {
                        HStack(spacing: 5) {
                            Circle().fill(Color.pink).frame(width: 6, height: 6)
                            Text(L10n.text("%lld untouched goals", model.pendingCount))
                                .font(.text(12, .semibold)).foregroundStyle(Color.pinkText)
                        }
                        .padding(.leading, 8).padding(.trailing, 9).frame(height: 22)
                        .background(Capsule().fill(Color.soft))
                    }
                    .buttonStyle(.plain)
                    .help(L10n.text("See today's goals"))
                }
            }
            .frame(minHeight: 22)
            ProgressBar(value: timing.progress(model.now))
        }
        .padding(.trailing, 2)
    }
}
