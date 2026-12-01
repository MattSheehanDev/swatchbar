import Carbon
import Foundation

/// A process-wide keyboard shortcut that does not need Accessibility permission.
final class HotKey {
    private var hotKey: EventHotKeyRef?
    private let identifier: UInt32
    private let box = HotKeyBox()

    /// ⌥⌘M opens the meter.
    static func toggleMeter() -> HotKey {
        HotKey(keyCode: UInt32(kVK_ANSI_M), modifiers: UInt32(cmdKey | optionKey), identifier: 1)
    }

    /// ⌥⌘P arms pick mode.
    static func pickColor() -> HotKey {
        HotKey(keyCode: UInt32(kVK_ANSI_P), modifiers: UInt32(cmdKey | optionKey), identifier: 2)
    }

    /// ⇧⌘C copies the reading as text. Registered only while the panel is open.
    static func copyText() -> HotKey {
        HotKey(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(cmdKey | shiftKey), identifier: 3)
    }

    /// ⌥⌘C copies the swatch. Registered only while the panel is open.
    static func copyImage() -> HotKey {
        HotKey(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(cmdKey | optionKey), identifier: 4)
    }

    init(keyCode: UInt32, modifiers: UInt32, identifier: UInt32) {
        self.identifier = identifier
        HotKey.installHandler()
        HotKey.registry[identifier] = box

        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: HotKey.signature, id: identifier)
        let status = RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref)
        if status != noErr {
            fputs("Swatchbar could not register hotkey \(identifier): \(status)\n", stderr)
            HotKey.registry[identifier] = nil
        }
        hotKey = ref
    }

    func setHandler(_ handler: @escaping () -> Void) {
        box.onPress = handler
    }

    deinit {
        if let hotKey {
            UnregisterEventHotKey(hotKey)
        }
        if HotKey.registry[identifier] === box {
            HotKey.registry[identifier] = nil
        }
    }

    private static let signature = OSType(0x5377_6272) // 'Swbr'
    private static var registry: [UInt32: HotKeyBox] = [:]
    private static var handler: EventHandlerRef?
    private static var installed = false

    private static func installHandler() {
        guard !installed else { return }
        installed = true
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ in
                guard let event else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr,
                      hotKeyID.signature == HotKey.signature,
                      let box = HotKey.registry[hotKeyID.id] else {
                    return OSStatus(eventNotHandledErr)
                }
                DispatchQueue.main.async {
                    box.onPress()
                }
                return noErr
            },
            1,
            &eventType,
            nil,
            &handler
        )
    }
}

final class HotKeyBox {
    var onPress: () -> Void = {}
}
