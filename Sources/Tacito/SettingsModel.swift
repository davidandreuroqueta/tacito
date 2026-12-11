import Foundation
import TacitoCore

enum SettingsPage: String, CaseIterable {
    case general, recording, transcription, ai, plugins, connect, permissions

    var title: String {
        switch self {
        case .general: return L10n.text("General")
        case .recording: return L10n.text("Recording")
        case .transcription: return L10n.text("Transcription")
        case .ai: return L10n.text("Artificial intelligence")
        case .plugins: return L10n.text("Plugins")
        case .connect: return L10n.text("Connect your AI")
        case .permissions: return L10n.text("Permissions")
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .recording: return "record.circle"
        case .transcription: return "waveform"
        case .ai: return "sparkles"
        case .plugins: return "puzzlepiece.extension"
        case .connect: return "point.3.connected.trianglepath.dotted"
        case .permissions: return "lock.shield"
        }
    }
}

@MainActor
final class SettingsModel: ObservableObject {
    @Published var page: SettingsPage = .general
    @Published var snapshot: AppSettings?
    @Published var error = ""
    @Published var saving: Set<String> = []
    @Published var test: LLMTest?
    @Published var testing = false
    @Published var models: ModelList?
    @Published var loadingModels = false
    @Published var usage: UsageReport?
    @Published var catalog: [CatalogPlugin] = []
    @Published var catalogError = ""
    @Published var opened: String?
    @Published var busyPlugins: Set<String> = []

    var onLoad: () -> Void = {}
    var onSet: (String, Any?) -> Void = { _, _ in }
    var onSecret: (String, String?) -> Void = { _, _ in }
    var onPreset: (ProviderPreset) -> Void = { _ in }
    var onTest: () -> Void = {}
    var onModels: () -> Void = {}
    var onUsage: () -> Void = {}
    var onCatalog: () -> Void = {}
    var onInstall: (String) -> Void = { _ in }
    var onUninstall: (String) -> Void = { _ in }
    var onShowFolder: (String) -> Void = { _ in }
    var onOpenURL: (URL) -> Void = { _ in }

    var llm: LLMSettings? { snapshot?.llm }
    var preset: ProviderPreset? { llm.map(ProviderPreset.current) }
}
