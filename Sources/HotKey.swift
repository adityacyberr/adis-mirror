import Carbon.HIToolbox

private let mirrorSignature: OSType = 0x41644D72 // AdMr
final class HotKey {
    private var handler: EventHandlerRef?
    private var registration: EventHotKeyRef?
    private var current = Shortcut.disabled
    private var nextID: UInt32 = 0
    private var activeID: UInt32 = 0
    let fire: () -> Void
    init(fire: @escaping () -> Void) {
        self.fire = fire
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, data in
            guard let event, let data else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<HotKey>.fromOpaque(data).takeUnretainedValue()
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.signature == mirrorSignature, id.id == owner.activeID else { return OSStatus(eventNotHandledErr) }
            DispatchQueue.main.async { owner.fire() }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    func install(_ shortcut: Shortcut) throws {
        if shortcut == current { return }
        var newRef: EventHotKeyRef?
        if shortcut != .disabled {
            nextID &+= 1
            guard handler != nil, RegisterEventHotKey(shortcut.key, shortcut.modifiers,
                    EventHotKeyID(signature: mirrorSignature, id: nextID), GetApplicationEventTarget(),
                    OptionBits(kEventHotKeyExclusive), &newRef) == noErr else {
                throw MirrorError("macOS could not reserve " + shortcut.rawValue + ". Choose a different shortcut in General.")
            }
        }
        if let registration { UnregisterEventHotKey(registration) }
        registration = newRef; current = shortcut; activeID = nextID
    }
    deinit {
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
    }
}
