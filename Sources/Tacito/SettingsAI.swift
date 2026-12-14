import SwiftUI
import TacitoCore

struct AISettings: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SettingsHeading(
                title: SettingsPage.ai.title,
                subtitle: L10n.text(
                    "Tácito uses a language model for summaries, tasks, the follow-up email, the live panel and Ask Tácito. Recording, transcribing and searching never use it."
                ))
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.text("Where it runs")).font(.text(13, .medium)).foregroundStyle(Color.secondary)
                    .padding(.leading, 4)
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10
                ) {
                    ForEach(ProviderPreset.all) { preset in ProviderCard(preset: preset, model: model) }
                }
            }
            if let llm = model.llm { ConnectionGroup(model: model, llm: llm) }
            AIModelsGroup(model: model)
            AIJobsGroup(model: model)
            UsageGroup(model: model)
        }
        .onAppear { model.onUsage() }
    }
}

enum PresetText {
    static func name(_ preset: ProviderPreset) -> String {
        switch preset.id {
        case "claude-code": return L10n.text("Claude Code")
        case "anthropic": return L10n.text("Anthropic API")
        case "openai": return L10n.text("OpenAI API")
        case "openrouter": return L10n.text("OpenRouter")
        case "ollama": return L10n.text("Ollama")
        case "lmstudio": return L10n.text("LM Studio")
        default: return L10n.text("Other compatible server")
        }
    }

    static func detail(_ preset: ProviderPreset) -> String {
        switch preset.id {
        case "claude-code": return L10n.text("Your Claude subscription, through the claude command. No key is stored.")
        case "anthropic": return L10n.text("Pay per use with your Anthropic key. Prompt caching lowers follow-ups.")
        case "openai": return L10n.text("Pay per use with your OpenAI key.")
        case "openrouter": return L10n.text("One key for many providers and models.")
        case "ollama": return L10n.text("Free and private: models running on this Mac.")
        case "lmstudio": return L10n.text("Free and private: the model loaded in LM Studio.")
        default: return L10n.text("Any server that speaks the OpenAI chat format.")
        }
    }

    static func symbol(_ preset: ProviderPreset) -> String {
        switch preset.place {
        case .subscription: return "person.crop.circle.badge.checkmark"
        case .cloud: return preset.id == "custom" ? "server.rack" : "cloud"
        case .local: return "desktopcomputer"
        }
    }

    static func place(_ preset: ProviderPreset) -> String {
        switch preset.place {
        case .subscription: return L10n.text("Your subscription")
        case .cloud: return L10n.text("Cloud · pay per use")
        case .local: return L10n.text("On this Mac · free")
        }
    }
}

struct ProviderCard: View {
    let preset: ProviderPreset
    @ObservedObject var model: SettingsModel

    var body: some View {
        let selected = model.preset?.id == preset.id
        Button {
            if !selected { model.onPreset(preset) }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: PresetText.symbol(preset)).font(.system(size: 15))
                    .foregroundStyle(selected ? Color.white : Color.ink)
                    .frame(width: 32, height: 32)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? Color.ink : Color.chip))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(PresetText.name(preset)).font(.text(13.5, .medium)).foregroundStyle(Color.ink)
                        Spacer(minLength: 4)
                        if selected {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(
                                Color.ink)
                        }
                    }
                    Text(PresetText.place(preset)).font(.text(11.5, .medium))
                        .foregroundStyle(preset.place == .local ? Color.green : Color.secondary)
                    Text(PresetText.detail(preset)).font(.text(12)).foregroundStyle(Color.secondary)
                        .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                }
            }
            .padding(12).frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Color.ink : Color.hairline, lineWidth: selected ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.saving.contains("llm.provider"))
    }
}

struct ConnectionGroup: View {
    @ObservedObject var model: SettingsModel
    let llm: LLMSettings

    var body: some View {
        SettingsGroup(title: L10n.text("Connection")) {
            switch llm.provider {
            case "claude-code":
                SettingsRow(
                    title: llm.claudeCode.found ? L10n.text("Claude Code found") : L10n.text("Claude Code not found"),
                    subtitle: llm.claudeCode.path
                        ?? L10n.text("Install Claude Code and sign in; Tácito looks for the claude command.")
                ) {
                    Image(systemName: llm.claudeCode.found ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(llm.claudeCode.found ? Color.green : Color.orange)
                }
            case "anthropic":
                endpoint(key: "llm.anthropic.base_url", endpoint: llm.anthropic, secret: "anthropic")
            default:
                endpoint(
                    key: "llm.openai_compatible.base_url", endpoint: llm.openaiCompatible, secret: "openai-compatible")
            }
            TestRow(model: model)
        }
    }

    @ViewBuilder private func endpoint(key: String, endpoint: ProviderEndpoint, secret: String) -> some View {
        SettingsRow(title: L10n.text("Server address"), subtitle: L10n.text("The base URL of the API")) {
            CommitField(placeholder: L10n.text("https://…"), value: endpoint.baseURL, width: 280) {
                model.onSet(key, $0)
            }
        }
        SettingsRow(
            title: L10n.text("API key"),
            subtitle: endpoint.keySet
                ? L10n.text("Saved in the macOS Keychain")
                : (endpoint.keyRequired || secret == "anthropic"
                    ? L10n.text("Needed. It is kept in the macOS Keychain, never in a file")
                    : L10n.text("Optional for local servers"))
        ) {
            HStack(spacing: 6) {
                CommitField(
                    placeholder: endpoint.keySet ? "••••••••" : L10n.text("Paste the key"), value: "", width: 200,
                    secure: true
                ) { if !$0.isEmpty { model.onSecret(secret, $0) } }
                if endpoint.keySet {
                    PillButton(title: L10n.text("Remove"), busy: model.saving.contains("secret-\(secret)")) {
                        model.onSecret(secret, nil)
                    }
                }
            }
        }
    }
}

struct TestRow: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        SettingsRow(title: L10n.text("Try the connection"), subtitle: subtitle, divider: false) {
            PillButton(title: L10n.text("Try"), symbol: "bolt", busy: model.testing) { model.onTest() }
        }
    }

    private var subtitle: String {
        guard let test = model.test else {
            return L10n.text("Sends a tiny message to the model and measures the answer")
        }
        return test.working
            ? L10n.text("It works · answered in %@ s", String(format: "%.1f", test.seconds))
            : L10n.text("It does not work: %@", test.detail)
    }
}
