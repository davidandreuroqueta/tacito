import SwiftUI
import TacitoCore

enum EngineText {
    static func title(_ engine: String) -> String {
        switch engine {
        case "whisper_cpp": return "whisper.cpp"
        case "mlx_whisper": return "MLX Whisper"
        case "parakeet": return "Parakeet"
        case "elevenlabs": return "ElevenLabs Scribe"
        default: return engine
        }
    }

    static func detail(_ engine: String) -> String {
        switch engine {
        case "whisper_cpp": return L10n.text("Local. Recommended: accurate and uses your Dictionary")
        case "mlx_whisper": return L10n.text("Local, on the Apple GPU")
        case "parakeet": return L10n.text("Local and very fast; it does not use the Dictionary")
        case "elevenlabs": return L10n.text("Cloud: the audio is sent to ElevenLabs and needs an API key")
        default: return ""
        }
    }
}

struct ConnectSettings: View {
    @ObservedObject var main: MainModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SettingsHeading(
                title: SettingsPage.connect.title,
                subtitle: L10n.text(
                    "Let Claude, ChatGPT, Codex, Cursor or Gemini search your meetings through a local, read-only MCP server."
                ))
            ConnectAIHeader(model: main)
        }
    }
}

struct PermissionsSettings: View {
    @ObservedObject var main: MainModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SettingsHeading(
                title: SettingsPage.permissions.title,
                subtitle: L10n.text("What macOS lets Tácito use. Everything stays on this Mac."))
            SettingsGroup {
                ForEach(Array(main.permissions.enumerated()), id: \.element.id) { index, row in
                    VStack(spacing: 0) {
                        PermissionRowView(row: row).padding(.horizontal, 14).padding(.vertical, 10)
                        if index < main.permissions.count - 1 {
                            Rectangle().fill(Color.hairline).frame(height: 1).padding(.leading, 14)
                        }
                    }
                }
            }
        }
    }
}
