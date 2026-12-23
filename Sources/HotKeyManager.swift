import Cocoa
import Carbon

final class HotKeyManager {
    private var hotKeyRefs: [EventHotKeyRef] = []
    private var eventHandler: EventHandlerRef?
    private var handlers: [UInt32: () -> Void] = [:]

    func registerShortcuts(handlers: [UInt32: () -> Void]) {
        unregisterAll()
        self.handlers = handlers

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData -> OSStatus in
            guard let event = event, let userData = userData else { return OSStatus(eventNotHandledErr) }
            var hkID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hkID
            )
            guard status == noErr else { return status }
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            let id = hkID.id
            DispatchQueue.main.async { manager.handlers[id]?() }
            return noErr
        }, 1, &eventType, selfPtr, &eventHandler)

        guard installStatus == noErr else {
            NSLog("SnapFlow: Could not install global shortcut handler (OSStatus %d).", installStatus)
            self.eventHandler = nil
            self.handlers.removeAll()
            return
        }

        let defaults: [(id: UInt32, preferenceKey: String, keyCode: UInt32, modifiers: NSEvent.ModifierFlags)] = [
            (1, "shortcut_fullScreen", UInt32(kVK_ANSI_3), [.command, .option]),
            (2, "shortcut_area", UInt32(kVK_ANSI_4), [.command, .option]),
            (3, "shortcut_ocr", UInt32(kVK_ANSI_2), [.command, .shift]),
            (4, "shortcut_scroll", UInt32(kVK_ANSI_6), [.command, .shift]),
            (5, "shortcut_qr", UInt32(kVK_ANSI_7), [.command, .shift]),
            (6, "shortcut_editor", UInt32(kVK_ANSI_E), [.command, .shift]),
            (7, "shortcut_pin", UInt32(kVK_ANSI_P), [.command, .shift])
        ]
        let preferences = UserDefaults.standard

        for shortcut in defaults {
            let savedKeyCode = preferences.object(forKey: "\(shortcut.preferenceKey)_keyCode") as? Int
            let keyCode = savedKeyCode.flatMap(UInt32.init(exactly:)) ?? shortcut.keyCode

            let savedModifiers = preferences.object(forKey: "\(shortcut.preferenceKey)_mods") as? Int
            let savedModifierRawValue = savedModifiers.flatMap(UInt.init(exactly:))
            let flags = savedModifierRawValue.map(NSEvent.ModifierFlags.init(rawValue:)) ?? shortcut.modifiers
            let modifiers = carbonModifiers(for: flags)
            let effectiveModifiers = modifiers == 0 ? carbonModifiers(for: shortcut.modifiers) : modifiers

            registerKey(id: shortcut.id, keyCode: keyCode, modifiers: effectiveModifiers)
        }
    }

    private func registerKey(id: UInt32, keyCode: UInt32, modifiers: UInt32) {
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x534E4150), id: id) // "SNAP"
        let status = RegisterEventHotKey(keyCode, modifiers, hkID, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref = ref {
            hotKeyRefs.append(ref)
        } else {
            NSLog("SnapFlow: Could not register global shortcut %u (OSStatus %d).", id, status)
        }
    }

    private func carbonModifiers(for flags: NSEvent.ModifierFlags) -> UInt32 {
        var modifiers: UInt32 = 0
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        return modifiers
    }

    func unregisterAll() {
        for ref in hotKeyRefs { UnregisterEventHotKey(ref) }
        hotKeyRefs.removeAll()
        handlers.removeAll()
        if let handler = eventHandler {
            RemoveEventHandler(handler)
            eventHandler = nil
        }
    }
}
