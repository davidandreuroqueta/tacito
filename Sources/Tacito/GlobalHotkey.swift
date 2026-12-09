import Carbon.HIToolbox
import Foundation
import TacitoSystem

@MainActor
final class GlobalHotkey {
    nonisolated(unsafe) private var hotKey: EventHotKeyRef?
    nonisolated(unsafe) private var handler: EventHandlerRef?
    private let identifier: UInt32
    nonisolated private static let actions = HotkeyActions()
    private static var nextIdentifier: UInt32 = 1
    private static let signature = OSType(0x5441_4349)

    init?(key: Int, modifiers: Int, action: @escaping @MainActor @Sendable () -> Void) {
        identifier = GlobalHotkey.nextIdentifier
        GlobalHotkey.nextIdentifier += 1
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(
            GetApplicationEventTarget(), GlobalHotkey.dispatch, 1, &pressed, nil, &handler)
        guard installed == noErr else {
            Log.write("hotkey: InstallEventHandler \(installed)")
            return nil
        }
        let hotKeyID = EventHotKeyID(signature: GlobalHotkey.signature, id: identifier)
        let registered = RegisterEventHotKey(
            UInt32(key), UInt32(modifiers), hotKeyID, GetApplicationEventTarget(), 0, &hotKey)
        guard registered == noErr else {
            Log.write("hotkey: could not register (\(registered)); is another app using it?")
            if let handler { RemoveEventHandler(handler) }
            return nil
        }
        GlobalHotkey.actions.set(identifier) { Task { @MainActor in action() } }
    }

    deinit {
        GlobalHotkey.actions.set(identifier, nil)
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }

    nonisolated private static let dispatch: EventHandlerUPP = { _, event, _ in
        var pressed = EventHotKeyID()
        GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
            MemoryLayout<EventHotKeyID>.size, nil, &pressed)
        let identifier = pressed.id
        guard let action = GlobalHotkey.actions.action(identifier) else { return noErr }
        action()
        return noErr
    }
}

final class HotkeyActions: @unchecked Sendable {
    private let lock = NSLock()
    private var actions: [UInt32: @Sendable () -> Void] = [:]

    func set(_ identifier: UInt32, _ action: (@Sendable () -> Void)?) { lock.withLock { actions[identifier] = action } }

    func action(_ identifier: UInt32) -> (@Sendable () -> Void)? { lock.withLock { actions[identifier] } }
}
