import CoreAudio
import Foundation
import TacitoCore

enum CA {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(
        _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    )
        -> AudioObjectPropertyAddress
    {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func read<T: BitwiseCopyable>(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ zero: T,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> T? {
        var propertyAddress = address(selector, scope)
        var value = zero
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &propertyAddress, 0, nil, &size, &value) == noErr ? value : nil
    }

    static func readList(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> [AudioObjectID] {
        var propertyAddress = address(selector, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &propertyAddress, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &propertyAddress, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    static func readText(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var propertyAddress = address(selector)
        var text: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &propertyAddress, 0, nil, &size, &text) == noErr,
            let value = text?.takeRetainedValue()
        else {
            return nil
        }
        return value as String
    }

    struct AudioProcess {
        let id: AudioObjectID
        let pid: pid_t
        let bundle: String
        let microphone: Bool
        let playsAudio: Bool
    }

    static func processes() -> [AudioProcess] {
        readList(system, kAudioHardwarePropertyProcessObjectList).map { id in
            AudioProcess(
                id: id,
                pid: read(id, kAudioProcessPropertyPID, pid_t(0)) ?? 0,
                bundle: readText(id, kAudioProcessPropertyBundleID) ?? "",
                microphone: (read(id, kAudioProcessPropertyIsRunningInput, UInt32(0)) ?? 0) != 0,
                playsAudio: (read(id, kAudioProcessPropertyIsRunningOutput, UInt32(0)) ?? 0) != 0)
        }
    }

    static func processOf(pid: pid_t) -> AudioObjectID? {
        var propertyAddress = address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var qualifier = pid
        var process = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            system, &propertyAddress, UInt32(MemoryLayout<pid_t>.size), &qualifier, &size, &process)
        return status == noErr && process != kAudioObjectUnknown ? process : nil
    }

    static func inputsOf(process: AudioObjectID) -> [AudioDeviceID] {
        readList(process, kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeInput)
    }

    static var defaultInput: AudioDeviceID? {
        read(system, kAudioHardwarePropertyDefaultInputDevice, AudioDeviceID(0)).flatMap { $0 == 0 ? nil : $0 }
    }
    static var defaultOutput: AudioDeviceID? {
        read(system, kAudioHardwarePropertyDefaultOutputDevice, AudioDeviceID(0)).flatMap { $0 == 0 ? nil : $0 }
    }
    static func uid(_ device: AudioDeviceID) -> String? { readText(device, kAudioDevicePropertyDeviceUID) }
    static func name(_ device: AudioDeviceID) -> String {
        readText(device, kAudioObjectPropertyName) ?? L10n.text("device %u", device)
    }
    static func isAlive(_ device: AudioDeviceID) -> Bool {
        (read(device, kAudioDevicePropertyDeviceIsAlive, UInt32(0)) ?? 0) != 0
    }
    static func inUse(_ device: AudioDeviceID) -> Bool {
        (read(device, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0)) ?? 0) != 0
    }
    static func hasInput(_ device: AudioDeviceID) -> Bool {
        inputChannels(device).reduce(0, +) > 0
    }
    static func inputChannels(_ device: AudioDeviceID) -> [Int] {
        var propertyAddress = address(kAudioDevicePropertyStreamConfiguration, kAudioObjectPropertyScopeInput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &propertyAddress, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        let raw = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(device, &propertyAddress, 0, nil, &size, raw) == noErr else { return [] }
        return UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self)).map {
            Int($0.mNumberChannels)
        }
    }

    enum Transport: String {
        case builtIn = "built-in"
        case bluetooth, usb, aggregate, virtual, other
    }

    static func transport(_ device: AudioDeviceID) -> Transport {
        switch read(device, kAudioDevicePropertyTransportType, UInt32(0)) ?? 0 {
        case kAudioDeviceTransportTypeBuiltIn: return .builtIn
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return .bluetooth
        case kAudioDeviceTransportTypeUSB: return .usb
        case kAudioDeviceTransportTypeAggregate: return .aggregate
        case kAudioDeviceTransportTypeVirtual: return .virtual
        default: return .other
        }
    }

    static func describe(_ device: AudioDeviceID) -> String { "\(name(device)) [\(transport(device).rawValue)]" }

    final class Listener {
        let object: AudioObjectID
        var address: AudioObjectPropertyAddress
        let block: AudioObjectPropertyListenerBlock
        let queue: DispatchQueue
        init?(
            _ object: AudioObjectID, _ selector: AudioObjectPropertySelector, queue: DispatchQueue,
            scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, _ onChange: @escaping () -> Void
        ) {
            self.object = object
            self.address = CA.address(selector, scope)
            self.queue = queue
            self.block = { _, _ in onChange() }
            guard AudioObjectAddPropertyListenerBlock(object, &address, queue, block) == noErr else { return nil }
        }
        func remove() { AudioObjectRemovePropertyListenerBlock(object, &address, queue, block) }
    }

    static func error(_ status: OSStatus, _ message: Phrase) -> NSError {
        let fourCharacterCode: String = {
            let code = UInt32(bitPattern: status)
            let bytes = [
                UInt8((code >> 24) & 0xff), UInt8((code >> 16) & 0xff), UInt8((code >> 8) & 0xff), UInt8(code & 0xff),
            ]
            return bytes.allSatisfy({ $0 >= 32 && $0 < 127 })
                ? " '" + String(bytes: bytes, encoding: .ascii)! + "'" : ""
        }()
        let described = L10n.phrase("%@ (code %d%@)", message.argument, status, fourCharacterCode)
        return NSError(
            domain: "Tacito", code: Int(status),
            userInfo: [NSLocalizedDescriptionKey: described.text, PhraseArgument.englishKey: described.english])
    }
}
