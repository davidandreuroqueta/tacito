import AppKit
import TacitoCore

@MainActor
enum PromptCapture {
    static let total = 2

    static func run(in destination: URL) -> [String] {
        let panel = PromptPanel()
        let committee = L10n.fixture("Acme product committee")
        let rollout = L10n.fixture("Rollout review with Northwind")
        let choices = [
            "16:00–16:30 · \(committee)", "16:00–17:00 · \(rollout)", EventChoice.noEvent.label { _ in "" },
        ]
        panel.showQuestion(
            title: L10n.text("Record this meeting?"), subtitle: "Teams · \(committee)",
            detail: "16:00–16:30" + L10n.text(" · %lld participants", 6), choices: choices)
        let question = paint(panel, "prompt-event-choice.png", in: destination)
        panel.close()
        return question + finished(in: destination)
    }

    private static func finished(in destination: URL) -> [String] {
        let panel = PromptPanel()
        panel.showFinished(
            title: L10n.text("Recording finished: %@", L10n.fixture("Acme product committee")),
            body: L10n.text("%lld min · %@. Transcribing in the background…", 32, StopReason.byHand.description),
            sends: ["SharePoint"],
            project: ProjectState(
                decision: ProjectDecision(project: "Acme", source: .auto), names: ["Acme", "Northwind"],
                reason: .series(3)),
            onSend: { _ in }, onProject: { _ in })
        defer { panel.close() }
        return paint(panel, "prompt-finished-send.png", in: destination)
    }

    private static func paint(_ panel: PromptPanel, _ name: String, in destination: URL) -> [String] {
        guard let window = panel.captureWindow else { return [] }
        let png = destination.appendingPathComponent(name)
        return PanelCapture.paint(window, in: png) ? [png.path] : []
    }
}
