import AVFoundation
import CoreAudio
import Foundation
import TacitoCore
import TacitoSystem

struct TapAggregate {
    let tap: AudioObjectID
    let description: CATapDescription
    let format: AVAudioFormat
    let aggregate: AudioObjectID
    let clock: AudioDeviceID
    let tapIndex: Int

    static func createTap(_ description: CATapDescription) throws -> (AudioObjectID, AVAudioFormat) {
        var tap = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateProcessTap(description, &tap)
        guard status == noErr, tap != kAudioObjectUnknown else {
            throw CA.error(
                status,
                L10n.phrase("could not create the audio tap; is the “System Audio Recording” permission missing?")
            )
        }
        var stream =
            CA.read(tap, kAudioTapPropertyFormat, AudioStreamBasicDescription()) ?? AudioStreamBasicDescription()
        guard stream.mSampleRate > 0, let format = AVAudioFormat(streamDescription: &stream) else {
            AudioHardwareDestroyProcessTap(tap)
            throw CA.error(-3, L10n.phrase("the tap has no format"))
        }
        return (tap, format)
    }

    static func createAggregate(clock: AudioDeviceID, tapUUID: UUID) throws -> AudioObjectID {
        guard let clockUID = CA.uid(clock) else { throw CA.error(-4, L10n.phrase("there is no output device")) }
        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Tacito (private tap)",
            kAudioAggregateDeviceUIDKey: "io.github.davidandreuroqueta.tacito.tap." + UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: clockUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: clockUID]],
            kAudioAggregateDeviceTapListKey: [
                [kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: tapUUID.uuidString]
            ],
        ]
        var aggregate = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateAggregateDevice(settings as CFDictionary, &aggregate)
        guard status == noErr, aggregate != kAudioObjectUnknown else {
            throw CA.error(status, L10n.phrase("could not create the private aggregate device"))
        }
        return aggregate
    }

    static func tapStreamIndex(of aggregate: AudioObjectID, format: AVAudioFormat) -> Int {
        let channels = CA.inputChannels(aggregate)
        let index = max(0, channels.count - 1)
        if channels.count > 1 {
            Log.write(
                "system: the aggregate has \(channels.count) input streams \(channels); reading only the tap's (#\(index))"
            )
        }
        if let last = channels.last, last != Int(format.channelCount) {
            Log.write("system: the tap stream has \(last) channels and the tap format \(format.channelCount)")
        }
        return index
    }

    func logRateMismatch() {
        let aggregateRate = CA.read(aggregate, kAudioDevicePropertyNominalSampleRate, Float64(0)) ?? 0
        let clockRate = CA.read(clock, kAudioDevicePropertyNominalSampleRate, Float64(0)) ?? 0
        let declared = format.sampleRate
        guard
            (aggregateRate > 0 && abs(aggregateRate - declared) > 1) || (clockRate > 0 && abs(clockRate - declared) > 1)
        else { return }
        Log.write(
            "system: the tap declares \(Int(declared)) Hz, the aggregate runs at \(Int(aggregateRate)) Hz and \(CA.name(clock)) at \(Int(clockRate)) Hz; the track will measure the real one"
        )
    }

    func destroy(ioProc: AudioDeviceIOProcID?) {
        if let ioProc {
            AudioDeviceStop(aggregate, ioProc)
            AudioDeviceDestroyIOProcID(aggregate, ioProc)
        }
        AudioHardwareDestroyAggregateDevice(aggregate)
        AudioHardwareDestroyProcessTap(tap)
    }
}

extension TapAggregate {
    static func make(for mode: SystemAudioCapture.Mode) throws -> TapAggregate {
        let description = try newDescription(for: mode)
        let (tap, format) = try createTap(description)
        do {
            guard let clock = chooseClock(for: mode) else {
                throw CA.error(-4, L10n.phrase("there is no output device"))
            }
            let aggregate = try createAggregate(clock: clock, tapUUID: description.uuid)
            return TapAggregate(
                tap: tap, description: description, format: format, aggregate: aggregate, clock: clock,
                tapIndex: tapStreamIndex(of: aggregate, format: format))
        } catch {
            AudioHardwareDestroyProcessTap(tap)
            throw error
        }
    }

    static func targetProcesses(for mode: SystemAudioCapture.Mode) -> [CA.AudioProcess] {
        guard case .processes(let bundles) = mode else { return [] }
        let ownPID = getpid()
        return CA.processes().filter { process in
            process.pid != ownPID && bundles.contains { process.bundle.lowercased().hasPrefix($0.lowercased()) }
        }
    }

    private static func chooseClock(for mode: SystemAudioCapture.Mode) -> AudioDeviceID? {
        for process in targetProcesses(for: mode) {
            let outputs = CA.readList(process.id, kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeOutput)
            if let output = outputs.first(where: {
                CA.isAlive($0) && CA.transport($0) != .aggregate && CA.uid($0) != nil
            }) {
                return output
            }
        }
        return CA.defaultOutput
    }

    private static func newDescription(for mode: SystemAudioCapture.Mode) throws -> CATapDescription {
        let description: CATapDescription
        switch mode {
        case .global:
            let excluded = CA.processOf(pid: getpid()).map { [$0] } ?? []
            description = CATapDescription(monoGlobalTapButExcludeProcesses: excluded)
        case .processes:
            let processes = targetProcesses(for: mode)
            guard !processes.isEmpty else {
                throw CA.error(-2, L10n.phrase("Core Audio does not see processes of the meeting app"))
            }
            description = CATapDescription(monoMixdownOfProcesses: processes.map { $0.id })
            if #available(macOS 26.0, *) {
                description.bundleIDs = Array(Set(processes.map { $0.bundle }.filter { !$0.isEmpty }))
                description.isProcessRestoreEnabled = true
            }
        }
        description.name = "Tacito"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        return description
    }

    func include(processes ids: [AudioObjectID]) -> OSStatus {
        description.processes = Array(Set(ids).union(description.processes))
        var address = CA.address(kAudioTapPropertyDescription)
        var reference: CATapDescription? = description
        return withUnsafeMutablePointer(to: &reference) { pointer in
            AudioObjectSetPropertyData(tap, &address, 0, nil, UInt32(MemoryLayout<CATapDescription?>.size), pointer)
        }
    }

    func summary(for mode: SystemAudioCapture.Mode) -> Phrase {
        let scope: Phrase
        switch mode {
        case .global: scope = L10n.phrase("the whole system except Tacito")
        case .processes(let bundles):
            scope = L10n.phrase("processes of %@ (%lld)", bundles.first ?? "?", description.processes.count)
        }
        return L10n.phrase("%@ · clock %@ · %lld Hz", scope.argument, CA.describe(clock), Int(format.sampleRate))
    }
}
