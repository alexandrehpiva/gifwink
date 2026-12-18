import Carbon.HIToolbox
import Foundation

/// Registers system-wide shortcuts with `RegisterEventHotKey`. It needs no Accessibility or
/// Input Monitoring permission because the system delivers only the registered combination.
/// Use from the main thread.
public final class CarbonShortcutRegistry: ShortcutRegistering {
    private static let signature: OSType = 0x4757_4B31  // 'GWK1'

    private final class Registration {
        let reference: EventHotKeyRef
        let shortcut: GlobalShortcut
        let handler: @Sendable () -> Void
        init(reference: EventHotKeyRef, shortcut: GlobalShortcut, handler: @escaping @Sendable () -> Void) {
            self.reference = reference
            self.shortcut = shortcut
            self.handler = handler
        }
    }

    private var registrations: [ShortcutRole: Registration] = [:]
    private var eventHandler: EventHandlerRef?

    public init() {}

    deinit {
        for role in Array(registrations.keys) { unregister(role: role) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    public func register(
        _ shortcut: GlobalShortcut, role: ShortcutRole, handler: @escaping @Sendable () -> Void
    ) throws {
        try installEventHandlerIfNeeded()
        // This app's own previous binding would collide with itself, so release it first and
        // put it back if the new combination is refused.
        let previous = registrations[role]
        unregister(role: role)
        var reference: EventHotKeyRef?
        let identifier = EventHotKeyID(signature: Self.signature, id: role.rawValue)
        let status = RegisterEventHotKey(
            shortcut.keyCode, shortcut.modifiers.rawValue, identifier, GetApplicationEventTarget(), 0,
            &reference)
        guard status == noErr, let reference else {
            if let previous { try? register(previous.shortcut, role: role, handler: previous.handler) }
            if status == OSStatus(eventHotKeyExistsErr) { throw ShortcutError.alreadyInUse }
            throw ShortcutError.registrationFailed(status)
        }
        registrations[role] = Registration(reference: reference, shortcut: shortcut, handler: handler)
    }

    public func unregister(role: ShortcutRole) {
        guard let registration = registrations.removeValue(forKey: role) else { return }
        UnregisterEventHotKey(registration.reference)
    }

    private func installEventHandlerIfNeeded() throws {
        guard eventHandler == nil else { return }
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var identifier = EventHotKeyID()
                let result = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &identifier)
                guard result == noErr else { return result }
                let registry = Unmanaged<CarbonShortcutRegistry>.fromOpaque(userData).takeUnretainedValue()
                registry.dispatch(identifier.id)
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
        guard status == noErr else { throw ShortcutError.registrationFailed(status) }
    }

    private func dispatch(_ rawRole: UInt32) {
        guard let role = ShortcutRole(rawValue: rawRole), let registration = registrations[role] else {
            return
        }
        let handler = registration.handler
        DispatchQueue.main.async { handler() }
    }
}
