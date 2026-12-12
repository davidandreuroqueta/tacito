import SwiftUI
import TacitoCore

struct PanelHeader: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                capsule
                Text(model.title.isEmpty ? L10n.text("Notes") : model.title)
                    .font(.text(14, .semibold)).foregroundStyle(Color.ink)
                    .lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 1) {
                    IconButton(
                        symbol: "camera.viewfinder",
                        help: L10n.text("Capture an area of the screen (pasted into the notes)"),
                        action: model.onCapture)
                    IconButton(
                        symbol: model.hiddenWhenSharing ? "eye.slash" : "eye",
                        help: model.hiddenWhenSharing
                            ? L10n.text("Hidden when sharing the screen (press to show it)")
                            : L10n.text("Visible when sharing the screen (press to hide it)"),
                        action: model.onToggleSharing)
                    IconButton(symbol: "xmark", help: L10n.text("Hide the panel (⌥⌘N)"), action: model.onClose)
                }
            }
            .frame(minHeight: 28)
            if model.state == .recording, let timing = model.timing { TimeRow(model: model, timing: timing) }
            if model.tabs.count > 1 { TabBar(model: model) }
        }
        .padding(.top, 12).padding(.leading, 14).padding(.trailing, 12).padding(.bottom, 10)
    }

    @ViewBuilder private var capsule: some View {
        switch model.state {
        case .recording:
            if let mention = model.namedMention {
                NamedChip(model: model, mention: mention)
            } else {
                recordingCapsule
            }
        case .finished:
            HStack(spacing: 6) {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                Text(L10n.text("Finished")).font(.text(12, .semibold))
            }
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 10).frame(height: 26)
            .background(Capsule().fill(Color.muted))
        case .loose:
            HStack(spacing: 7) {
                Bars(color: .secondary.opacity(0.5), animate: false)
                Text(L10n.text("Note")).font(.text(12, .semibold))
            }
            .foregroundStyle(Color.secondary)
            .padding(.leading, 9).padding(.trailing, 10).frame(height: 26)
            .overlay(Capsule(style: .circular).strokeBorder(Color.border, lineWidth: 1.5))
        }
    }

    private var recordingCapsule: some View {
        HStack(spacing: 7) {
            Bars()
            Text(WindowRules.duration(model.seconds)).font(.text(13, .semibold)).monospacedDigit()
                .foregroundStyle(Color.pinkText)
        }
        .padding(.leading, 9).padding(.trailing, 10).frame(height: 26)
        .background(Capsule().fill(Color.soft))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.text("Recording, %@", WindowRules.duration(model.seconds)))
    }
}
