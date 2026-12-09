import AVFoundation
import CoreAudio
import Foundation
import TacitoCore
import TacitoSystem

extension SystemAudioCapture {
    func setUp() throws {
        let built = try TapAggregate.make(for: mode)
        setup = built
        try startReading(built)
        built.logRateMismatch()
        track.remeasure()
        listen(to: built)
        recordHistory(built)
        retries = 0
        reattachPending = false
        lastStart = Clock.now
    }

    func startReading(_ built: TapAggregate) throws {
        var proc: AudioDeviceIOProcID?
        let index = built.tapIndex
        let format = built.format
        let track = track
        var status = AudioDeviceCreateIOProcIDWithBlock(&proc, built.aggregate, nil) { _, input, inputTime, _, _ in
            guard let buffer = AVAudioPCMBuffer.copy(of: input, index: index, format: format) else { return }
            let stamp = inputTime.pointee
            let start =
                stamp.mFlags.contains(.hostTimeValid)
                ? Clock.seconds(host: stamp.mHostTime)
                : Clock.now - Double(buffer.frameLength) / format.sampleRate
            track.receive(buffer, at: start)
        }
        guard status == noErr, let proc else {
            tearDown()
            throw CA.error(status, L10n.phrase("could not create the IOProc"))
        }
        ioProc = proc
        status = AudioDeviceStart(built.aggregate, proc)
        guard status == noErr else {
            tearDown()
            throw CA.error(status, L10n.phrase("the aggregate does not start"))
        }
    }

    func listen(to built: TapAggregate) {
        let clock = built.clock
        setupListeners = [
            CA.Listener(built.tap, kAudioTapPropertyFormat, queue: queue) { [weak self] in
                self?.schedule(reason: L10n.phrase("tap format changed"))
            },
            CA.Listener(clock, kAudioDevicePropertyNominalSampleRate, queue: queue) { [weak self] in
                Log.write("system: rate of \(CA.name(clock)) changed; not rebuilding, measuring again")
                self?.track.remeasure()
            },
            CA.Listener(clock, kAudioDevicePropertyDeviceIsAlive, queue: queue) { [weak self] in
                guard !CA.isAlive(clock) else { return }
                self?.schedule(reason: L10n.phrase("%@ disconnected", CA.name(clock)))
            },
            CA.Listener(built.aggregate, kAudioDevicePropertyNominalSampleRate, queue: queue) { [weak self] in
                self?.track.remeasure()
            },
        ].compactMap { $0 }
    }

    func recordHistory(_ built: TapAggregate) {
        let entry = built.summary(for: mode)
        if history.last != entry.text { history.append(entry.text) }
        Log.write("system: tap active: \(entry.english)")
    }

    func tearDown() {
        for listener in setupListeners { listener.remove() }
        setupListeners = []
        setup?.destroy(ioProc: ioProc)
        ioProc = nil
        setup = nil
    }

    func updateProcesses() {
        guard !stopped, !reattachPending, let setup, case .processes = mode else { return }
        let ids = TapAggregate.targetProcesses(for: mode).map { $0.id }
        guard !ids.isEmpty, !Set(ids).isSubset(of: Set(setup.description.processes)) else { return }
        let status = setup.include(processes: ids)
        if status == noErr {
            Log.write("system: tap updated to \(setup.description.processes.count) processes")
        } else {
            schedule(reason: L10n.phrase("new processes (could not update the tap: %d)", status))
        }
    }
}
