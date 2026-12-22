import Cocoa
import Carbon

final class HotKeyManager {
    private var hotKeyRefs: [EventHotKeyRef] = []
    private var eventHandler: EventHandlerRef?
    private var handlers: [UInt32: () -> Void] = [:]

    func registerDefaultShortcuts(
        onFullScreen: @escaping () -> Void,
        onArea: @escaping () -> Void,
        onScrollingCapture: @escaping () -> Void,
        onScanQR: @escaping () -> Void
    ) {
        unregisterAll()
        handlers[1] = onFullScreen
        handlers[2] = onArea
        handlers[4] = onScrollingCapture
        handlers[5] = onScanQR

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData -> OSStatus in
            guard let event = event, let userData = userData else { return OSStatus(eventNotHandledErr) }
            var hkID = EventHotKeyID()
            GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hkID
            )
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { manager.handlers[hkID.id]?() }
            return noErr
        }, 1, &eventType, selfPtr, &eventHandler)

        let mods = UInt32(cmdKey | shiftKey)
        registerKey(id: 1, keyCode: UInt32(kVK_ANSI_3), modifiers: mods) // ⌘⇧3
        registerKey(id: 2, keyCode: UInt32(kVK_ANSI_4), modifiers: mods) // ⌘⇧4
        registerKey(id: 4, keyCode: UInt32(kVK_ANSI_6), modifiers: mods) // ⌘⇧6
        registerKey(id: 5, keyCode: UInt32(kVK_ANSI_7), modifiers: mods) // ⌘⇧7
    }

    private func registerKey(id: UInt32, keyCode: UInt32, modifiers: UInt32) {
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x534E4150), id: id) // "SNAP"
        if RegisterEventHotKey(keyCode, modifiers, hkID, GetApplicationEventTarget(), 0, &ref) == noErr, let ref = ref {
            hotKeyRefs.append(ref)
        }
    }

    func unregisterAll() {
        for ref in hotKeyRefs { UnregisterEventHotKey(ref) }
        hotKeyRefs.removeAll()
        if let handler = eventHandler {
            RemoveEventHandler(handler)
            eventHandler = nil
        }
    }
}
