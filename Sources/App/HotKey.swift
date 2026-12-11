import AppKit
import Carbon.HIToolbox

@MainActor
final class HotKey {
    private var registration: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        guard let target = GetApplicationEventTarget() else { return }
        InstallEventHandler(target, { _, event, userdata in
            guard let event, let userdata else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let error = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard error == noErr, id.signature == 0x57524C59, id.id == 1 else { return OSStatus(eventNotHandledErr) }
            let pointer = UInt(bitPattern: userdata)
            Task { @MainActor in
                guard let raw = UnsafeRawPointer(bitPattern: pointer) else { return }
                Unmanaged<HotKey>.fromOpaque(raw).takeUnretainedValue().action()
            }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func update(key: UInt32?) -> Bool {
        if let registration { UnregisterEventHotKey(registration); self.registration = nil }
        guard let key else { return true }
        guard handler != nil else { return false }
        let modifiers = UInt32(cmdKey | optionKey | controlKey)
        let id = EventHotKeyID(signature: 0x57524C59, id: 1)
        return RegisterEventHotKey(key, modifiers, id, GetApplicationEventTarget(), 0, &registration) == noErr
    }
}
