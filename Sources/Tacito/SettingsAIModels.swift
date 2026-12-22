import SwiftUI
import TacitoCore

enum RoleText {
    static func title(_ role: String) -> String {
        switch role {
        case "summary": return L10n.text("Summary")
        case "after": return L10n.text("Sections and tasks")
        case "email": return L10n.text("Follow-up email")
        case "live": return L10n.text("Live panel and Ask Tácito")
        case "brief": return L10n.text("Brief before a meeting")
        case "ask": return L10n.text("Ask Tácito")
        default: return role
        }
    }

    static func detail(_ role: String) -> String {
        switch role {
        case "summary": return L10n.text("Once per meeting, with the whole transcript")
        case "after": return L10n.text("Once per meeting, from the transcript and your notes")
        case "email": return L10n.text("Only when you ask for a draft")
        case "live": return L10n.text("Only when you ask, during or after a meeting")
        case "brief": return L10n.text("Before a calendar meeting, from earlier ones")
        default: return ""
        }
    }
}

struct AIModelsGroup: View {
    @ObservedObject var model: SettingsModel
    @State private var advanced = false

    var body: some View {
        let llm = model.llm
        SettingsGroup(
            title: L10n.text("Models"),
            footer: llm?.provider == "claude-code"
                ? L10n.text(
                    "With Claude Code, use haiku for the cheapest and fastest answers, sonnet or opus for better ones.")
                : nil
        ) {
            SettingsRow(
                title: L10n.text("Model for everything"),
                subtitle: llm?.model("default") == nil ? current : nil
            ) {
                HStack(spacing: 6) {
                    CommitField(
                        placeholder: llm?.effectiveModel("summary") ?? "", value: llm?.model("default") ?? "",
                        width: 200
                    ) { model.onSet("llm.models.default", $0.isEmpty ? nil : $0) }
                    modelMenu
                }
            }
            SettingsRow(title: L10n.text("A different model per job"), divider: advanced) {
                Toggle("", isOn: $advanced).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            if advanced {
                ForEach(Array(SettingsCommand.roles.enumerated()), id: \.element) { index, role in
                    SettingsRow(
                        title: RoleText.title(role), subtitle: RoleText.detail(role),
                        divider: index < SettingsCommand.roles.count - 1
                    ) {
                        CommitField(
                            placeholder: llm?.effectiveModel(role) ?? "", value: llm?.model(role) ?? "", width: 200
                        ) { model.onSet("llm.models.\(role)", $0.isEmpty ? nil : $0) }
                    }
                }
            }
        }
        .onAppear {
            if let llm = model.llm { advanced = SettingsCommand.roles.contains { llm.model($0) != nil } }
        }
    }

    private var current: String {
        guard let name = model.llm?.effectiveModel("summary") else {
            return L10n.text("Choose a model: this provider has no default one")
        }
        return L10n.text("Now: %@", name)
    }

    private var modelMenu: some View {
        Menu {
            if model.loadingModels {
                Text(L10n.text("Looking for models…"))
            } else if let list = model.models {
                if let error = list.error { Text(L10n.text("I could not list them: %@", error)) }
                ForEach(list.models, id: \.self) { name in
                    Button(name) { model.onSet("llm.models.default", name) }
                }
            }
            Divider()
            Button(L10n.text("Look for models")) { model.onModels() }
        } label: {
            Image(systemName: "list.bullet").font(.system(size: 12))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help(L10n.text("Models that this provider offers"))
        .onAppear { if model.models == nil { model.onModels() } }
    }
}

struct AIJobsGroup: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        SettingsGroup(
            title: L10n.text("When Tácito calls the model"),
            footer: L10n.text("Only text is sent: the transcript, your notes and your question. Never the audio.")
        ) {
            SettingsToggle(
                title: L10n.text("Summary after every meeting"),
                subtitle: L10n.text("Off: the meeting is transcribed and indexed, but nothing is sent to a model"),
                isOn: model.snapshot?.summaryEnabled ?? true
            ) { model.onSet("summary.enabled", $0) }
            SettingsToggle(
                title: L10n.text("Sections, tasks and email"),
                subtitle: L10n.text("The Overview tab; one more call per meeting"), divider: false,
                isOn: model.snapshot?.summaryStructured ?? true
            ) { model.onSet("summary.structured", $0) }
        }
    }
}

struct UsageGroup: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        SettingsGroup(
            title: L10n.text("Usage in the last 30 days"),
            footer: model.llm?.provider == "claude-code"
                ? L10n.text(
                    "With Claude Code it counts against your subscription limits; the cost is what the same calls would cost on the API."
                )
                : L10n.text("Counted on this Mac, from what each provider reports. Prompts and answers are not stored.")
        ) {
            if let usage = model.usage, usage.total.calls > 0 {
                SettingsRow(title: L10n.text("Total")) { totals(usage.total) }
                let roles = usage.byRole.keys.sorted { (usage.byRole[$0]?.calls ?? 0) > (usage.byRole[$1]?.calls ?? 0) }
                ForEach(Array(roles.enumerated()), id: \.element) { index, role in
                    SettingsRow(title: RoleText.title(role), divider: index < roles.count - 1) {
                        if let totals = usage.byRole[role] { self.totals(totals) }
                    }
                }
            } else {
                SettingsRow(
                    title: L10n.text("No calls yet"), subtitle: L10n.text("They appear here as Tácito uses the model"),
                    divider: false
                ) {
                    EmptyView()
                }
            }
        }
    }

    private func totals(_ totals: UsageTotals) -> some View {
        HStack(spacing: 14) {
            Text(L10n.text("%lld calls", totals.calls))
            if let input = totals.inputTokens, let output = totals.outputTokens {
                Text(L10n.text("%@ tokens", UsageFormat.tokens(input + output)))
            }
            if let cost = totals.costUSD { Text(UsageFormat.dollars(cost)) }
        }
        .font(.text(12.5)).monospacedDigit().foregroundStyle(Color.secondary)
    }
}
