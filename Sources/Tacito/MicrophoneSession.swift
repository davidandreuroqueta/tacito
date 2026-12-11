import AVFoundation
import CoreAudio
import Foundation
import ObjCExceptionCatcher
import TacitoCore
import TacitoSystem

struct MicrophoneSession {
    let session: AVCaptureSession
    let receiver: MicrophoneReceiver

    static func captureDevice(for device: AudioDeviceID?) -> AVCaptureDevice? {
        guard let device, let uid = CA.uid(device) else { return nil }
        return AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified
        ).devices.first { $0.uniqueID == uid }
    }

    static func builtInMicrophone() -> AudioDeviceID? {
        CA.readList(CA.system, kAudioHardwarePropertyDevices).first {
            CA.transport($0) == .builtIn && CA.hasInput($0)
        }
    }

    static func choose(meeting: AudioDeviceID?, rejected: AudioDeviceID?) -> AudioDeviceID? {
        if let meeting, meeting != rejected, CA.isAlive(meeting), CA.hasInput(meeting),
            CA.transport(meeting) != .aggregate
        {
            return meeting
        }
        guard let fallback = CA.defaultInput else { return builtInMicrophone() }
        guard CA.transport(fallback) == .bluetooth, let builtIn = builtInMicrophone() else { return fallback }
        Log.write(
            "mic: the default input is Bluetooth (\(CA.name(fallback))) and the meeting may not use it; using the built-in one"
        )
        return builtIn
    }

    static func open(_ device: AVCaptureDevice, into track: WAVTrack) throws -> MicrophoneSession {
        let input = try AVCaptureDeviceInput(device: device)
        let session = AVCaptureSession()
        let output = AVCaptureAudioDataOutput()
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsNonInterleaved: true,
            AVLinearPCMIsBigEndianKey: false, AVNumberOfChannelsKey: 1,
        ]
        let receiver = MicrophoneReceiver(track: track)
        output.setSampleBufferDelegate(receiver, queue: DispatchQueue(label: "tacito.mic.samples", qos: .userInitiated))
        session.beginConfiguration()
        guard session.canAddInput(input) else {
            throw CA.error(-1, L10n.phrase("the session does not accept the microphone"))
        }
        session.addInput(input)
        guard session.canAddOutput(output) else {
            throw CA.error(-1, L10n.phrase("the session does not accept the audio output"))
        }
        session.addOutput(output)
        session.commitConfiguration()
        var exception: NSError?
        guard TCTCatchException({ session.startRunning() }, &exception) else {
            throw exception ?? CA.error(-1, L10n.phrase("the microphone does not start"))
        }
        return MicrophoneSession(session: session, receiver: receiver)
    }

    func close() { _ = TCTCatchException({ session.stopRunning() }, nil) }
}
