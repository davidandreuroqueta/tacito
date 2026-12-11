import SwiftUI
import TacitoCore

struct GeneralSettings: View {
    @ObservedObject var main: MainModel
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SettingsHeading(title: SettingsPage.general.title)
            ConnectAIHeader(model: main)
            SettingsGroup(title: L10n.text("You")) {
                SettingsRow(
                    title: L10n.text("Your name"), subtitle: L10n.text("How your voice is labelled in transcripts")
                ) {
                    CommitField(placeholder: L10n.text("Your name"), value: model.snapshot?.me ?? "") {
                        model.onSet("me", $0)
                    }
                }
                SettingsRow(
                    title: L10n.text("Language of summaries"),
                    subtitle: L10n.text("Summaries, tasks, briefs and answers are written in it"), divider: false
                ) {
                    Picker(
                        "",
                        selection: Binding(
                            get: { model.snapshot?.language ?? "en" }, set: { model.onSet("language", $0) })
                    ) {
                        Text(L10n.text("English")).tag("en")
                        Text(L10n.text("Spanish")).tag("es")
                    }
                    .labelsHidden().pickerStyle(.segmented).frame(width: 180)
                }
            }
            SettingsGroup(title: L10n.text("Follow-up email")) {
                SettingsRow(
                    title: L10n.text("Your email"), subtitle: L10n.text("Left out of the recipients of the drafts")
                ) {
                    CommitField(placeholder: L10n.text("you@company.com"), value: model.snapshot?.myEmail ?? "") {
                        model.onSet("email.my_email", $0.isEmpty ? nil : $0)
                    }
                }
                SettingsRow(
                    title: L10n.text("Writing style"),
                    subtitle: L10n.text("A short guide, or the path of a file with one"), divider: false
                ) {
                    CommitField(
                        placeholder: L10n.text("Short sentences, no greetings"), value: model.snapshot?.emailStyle ?? ""
                    ) {
                        model.onSet("email.style", $0.isEmpty ? nil : $0)
                    }
                }
            }
            SettingsGroup(title: L10n.text("App")) {
                SettingsRow(title: L10n.text("Meetings folder"), subtitle: main.recordingsFolder) {
                    PillButton(title: L10n.text("Open"), symbol: "folder") { main.openFolder() }
                }
                SettingsToggle(
                    title: L10n.text("Open at login"), subtitle: L10n.text("So no meeting goes unnoticed"),
                    divider: false, isOn: main.openAtLogin
                ) { main.setLoginItem($0) }
                .disabled(!main.loginAvailable)
            }
        }
    }
}

struct RecordingSettings: View {
    @ObservedObject var main: MainModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SettingsHeading(
                title: SettingsPage.recording.title,
                subtitle: L10n.text("Tácito never records unless you press Record."))
            SettingsGroup(title: L10n.text("When recording")) {
                SettingsToggle(
                    title: L10n.text("Also record the screen"),
                    subtitle: L10n.text("Video of the meeting screen, without Tácito's windows"), isOn: main.withScreen
                ) { main.setScreen($0) }
                SettingsToggle(
                    title: L10n.text("Open the notes"), subtitle: L10n.text("Also with ⌥⌘N, recording or not"),
                    isOn: main.openNotesOnRecord
                ) { main.setOpenNotes($0) }
                SettingsToggle(
                    title: L10n.text("Background transcription"),
                    subtitle: L10n.text("Every minute while recording, so Live answers sooner"),
                    isOn: main.backgroundTranscription
                ) { main.setBackgroundTranscription($0) }
                SettingsToggle(
                    title: L10n.text("Show live transcript"),
                    subtitle: L10n.text("Transcript tab in the panel while recording"), divider: false,
                    isOn: main.showLiveTranscript
                ) { main.setTranscription($0) }
            }
        }
    }
}

struct TranscriptionSettings: View {
    @ObservedObject var main: MainModel
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SettingsHeading(
                title: SettingsPage.transcription.title,
                subtitle: L10n.text("Transcription runs on this Mac unless you choose ElevenLabs."))
            SettingsGroup(
                title: L10n.text("Engine"), footer: L10n.text("The engine is used for the next meetings you record.")
            ) {
                let engines = model.snapshot?.engines ?? []
                ForEach(Array(engines.enumerated()), id: \.element) { index, engine in
                    engineRow(engine, last: index == engines.count - 1)
                }
            }
            SettingsGroup(title: L10n.text("Speakers")) {
                SettingsToggle(
                    title: L10n.text("Tell voices apart"),
                    subtitle: L10n.text("Separates who speaks with pyannote, on this Mac"), divider: true,
                    isOn: model.snapshot?.voicesEnabled ?? true
                ) { model.onSet("voices.enabled", $0) }
                SettingsRow(
                    title: MainSection.dictionary.title,
                    subtitle: L10n.text("Names and terms the transcription must spell correctly"), divider: false
                ) {
                    PillButton(title: L10n.text("Open"), symbol: "character.book.closed") { main.section = .dictionary }
                }
            }
        }
    }

    private func engineRow(_ engine: String, last: Bool) -> some View {
        let selected = model.snapshot?.engine == engine
        return Button {
            if !selected { model.onSet("engine", engine) }
        } label: {
            SettingsRow(title: EngineText.title(engine), subtitle: EngineText.detail(engine), divider: !last) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16)).foregroundStyle(selected ? Color.ink : Color.secondary.opacity(0.5))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
