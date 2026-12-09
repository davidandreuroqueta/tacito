import SwiftUI
import TacitoCore

struct SettingsForm: View {
    @ObservedObject var model: MainModel

    var body: some View {
        Form {
            recordingSection
            Section(L10n.text("Recordings")) {
                HStack {
                    Text(model.recordingsFolder).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(
                        .middle
                    )
                    .textSelection(.enabled)
                    Spacer()
                    Button(L10n.text("Open")) { model.openFolder() }
                }
            }
            Section(L10n.text("Permissions")) { ForEach(model.permissions) { PermissionRowView(row: $0) } }
            Section {
                Toggle(
                    L10n.text("Open at login"),
                    isOn: Binding(get: { model.openAtLogin }, set: { model.setLoginItem($0) })
                )
                .disabled(!model.loginAvailable)
            }
            PluginsSection(model: model)
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onAppear { model.loadPlugins() }
    }

    private var recordingSection: some View {
        Section {
            Toggle(isOn: Binding(get: { model.withScreen }, set: { model.setScreen($0) })) {
                Text(L10n.text("Also record the screen"))
                Text(L10n.text("Video of the meeting screen, without Tácito's windows")).font(.caption)
            }
            Toggle(isOn: Binding(get: { model.openNotesOnRecord }, set: { model.setOpenNotes($0) })) {
                Text(L10n.text("Open the notes"))
                Text(L10n.text("Also with ⌥⌘N, recording or not")).font(.caption)
            }
            Toggle(
                isOn: Binding(get: { model.backgroundTranscription }, set: { model.setBackgroundTranscription($0) })
            ) {
                Text(L10n.text("Background transcription"))
                Text(L10n.text("Every minute while recording, so Live answers sooner")).font(.caption)
            }
            Toggle(isOn: Binding(get: { model.showLiveTranscript }, set: { model.setTranscription($0) })) {
                Text(L10n.text("Show live transcript"))
                Text(L10n.text("Transcript tab in the panel while recording")).font(.caption)
            }
        } header: {
            VStack(alignment: .leading, spacing: 0) {
                ConnectAIHeader(model: model)
                Text(L10n.text("When recording"))
            }
        }
    }
}
