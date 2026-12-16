import AppKit
import TacitoCore

@MainActor
enum PromptCapture {
    static let total = 1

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
        defer { panel.close() }
        guard let window = panel.captureWindow else { return [] }
        let png = destination.appendingPathComponent("prompt-event-choice.png")
        return PanelCapture.paint(window, in: png) ? [png.path] : []
    }
}
