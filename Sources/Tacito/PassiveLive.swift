import Foundation
import TacitoCore
import TacitoSystem

@MainActor
final class PassiveLive {
    let model: PanelModel
    var live: LiveProcess?
    var showTranscript = false
    private(set) var folder: URL?
    private var namedNotice = NamedNotice()
    private var segmentsInFlight = false
    private var cardsInFlight = false

    init(model: PanelModel) { self.model = model }

    func load(_ meetingFolder: URL, fresh: Bool, recording: Bool) {
        if fresh { start(meetingFolder) }
        if let panel = contents(meetingFolder, LiveTranscript.panelFile).flatMap(LivePanel.read) {
            model.livePanel = LivePanel.next(previous: model.livePanel, result: .success(panel))
        }
        if let cards = contents(meetingFolder, LiveTranscript.cardsFile).flatMap(Card.readStored),
            cards != model.cards
        {
            model.cards = cards
        }
        if recording { refreshSegments(meetingFolder) }
    }

    func drop() { folder = nil }

    func heartbeat(_ now: Date) {
        let mention = namedNotice.visible(now: now)
        if model.namedMention != mention { model.namedMention = mention }
    }

    func afterCatchUp(_ meetingFolder: URL, mentions: [Mention], now: Date = Date()) {
        guard folder == meetingFolder else { return }
        if !mentions.isEmpty {
            namedNotice.receive(mentions, now: now)
            Log.write("live: you were mentioned (\(mentions.count))")
            heartbeat(now)
        }
        refreshSegments(meetingFolder)
        refreshCards(meetingFolder)
    }

    func panelReceived(_ meetingFolder: URL, _ result: Result<LivePanel, CommandFailure>) {
        guard folder == meetingFolder else { return }
        let next = LivePanel.next(previous: model.livePanel, result: result)
        if next != model.livePanel { model.livePanel = next }
        if case .success(let panel) = result { afterCatchUp(meetingFolder, mentions: panel.mentions) }
    }

    func refreshSegments(_ meetingFolder: URL) {
        guard showTranscript, !segmentsInFlight, let live else { return }
        segmentsInFlight = true
        let since = LiveTranscript.nextSince(coveredUntil: model.coveredUntil)
        live.segments(folder: meetingFolder, since: since) { [weak self] result in
            guard let self else { return }
            self.segmentsInFlight = false
            guard self.folder == meetingFolder, case .success(let transcript) = result else { return }
            let merged = LiveTranscript.merge(self.model.segments, transcript.segments)
            if merged != self.model.segments { self.model.segments = merged }
            if transcript.coveredUntil != self.model.coveredUntil { self.model.coveredUntil = transcript.coveredUntil }
        }
    }

    private func refreshCards(_ meetingFolder: URL) {
        guard !cardsInFlight, let live else { return }
        cardsInFlight = true
        live.cards(folder: meetingFolder) { [weak self] result in
            guard let self else { return }
            self.cardsInFlight = false
            guard self.folder == meetingFolder, case .success(let response) = result, response.cards != self.model.cards
            else { return }
            self.model.cards = response.cards
        }
    }

    private func start(_ meetingFolder: URL) {
        folder = meetingFolder
        namedNotice = NamedNotice()
        segmentsInFlight = false
        cardsInFlight = false
        model.segments = []
        model.coveredUntil = 0
        model.transcriptQuery = ""
        model.speakerFilter = .all
        model.activeMatch = 0
        model.livePanel = nil
        model.insertedPanelItems = []
        model.namedMention = nil
        model.mention = nil
        model.cards = []
    }

    private func contents(_ meetingFolder: URL, _ file: String) -> Data? {
        try? Data(contentsOf: MeetingFiles.url(file, in: meetingFolder))
    }
}
