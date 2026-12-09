import SwiftUI
import TacitoCore

struct VoicesView: View {
    @ObservedObject var model: VoicesModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.text("Voices")).font(.title3.weight(.semibold))
                Text(model.title).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 6)
            Form {
                if !model.error.isEmpty {
                    Section {
                        Label(model.error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange).font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !model.voices.isEmpty {
                    Section {
                        ForEach(model.voices) { voice in row(voice) }
                    } footer: {
                        Text(
                            L10n.text(
                                "Listen to each voice with ▶ and type who it is. When you save, Tácito learns these voices and recognizes them on its own in future meetings (everything stays on this Mac)."
                            )
                        )
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            footer
        }
        .frame(width: 480)
        .frame(minHeight: 260)
        .background(Color(nsColor: .windowBackgroundColor))
        .environment(\.colorScheme, .light)
    }

    private var footer: some View {
        HStack {
            Text(model.state).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            Spacer()
            if model.saving { ProgressView().controlSize(.small) }
            Button(L10n.text("Close")) {
                model.stop()
                model.close()
            }.keyboardShortcut(.cancelAction)
            Button(L10n.text("Save names")) { model.store() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(model.saving || !model.hasChanges)
        }
        .padding(.horizontal, 20).padding(.bottom, 16).padding(.top, 2)
    }

    private func row(_ voice: Voice) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Button {
                model.playSample(voice)
            } label: {
                Image(systemName: model.playing == voice.id ? "stop.circle.fill" : "play.circle.fill").font(.title2)
            }
            .buttonStyle(.plain).foregroundStyle(Color.accentColor)
            .help(model.playing == voice.id ? L10n.text("Stop") : L10n.text("Listen to a few seconds of this voice"))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    TextField(
                        voice.id,
                        text: Binding(get: { model.typed[voice.id] ?? "" }, set: { model.typed[voice.id] = $0 })
                    )
                    .textFieldStyle(.roundedBorder)
                    .disabled(model.saving)
                    if !model.invitees.isEmpty {
                        Menu {
                            ForEach(model.invitees, id: \.self) { name in Button(name) { model.typed[voice.id] = name }
                            }
                        } label: {
                            Image(systemName: "person.crop.circle.badge.plus")
                        }
                        .menuStyle(.borderlessButton).fixedSize().disabled(model.saving)
                        .help(L10n.text("Choose among the meeting's invitees"))
                    }
                }
                Text(
                    L10n.text(
                        "%@ · %@ speaking · %@", voice.id, Voices.duration(voice.seconds), Voices.sourceLabel(voice))
                )
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
