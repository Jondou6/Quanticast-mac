import Carbon.HIToolbox
import Foundation

/// Control-Shift and a letter, from any app. These need no extra permission.
final class HotKeys {
    private let actions: [() -> Void]
    private var handler: EventHandlerRef?, refs: [EventHotKeyRef?] = []
    init(_ keys: [(String, () -> Void)]) {
        actions = keys.map(\.1); let codes = ["R": kVK_ANSI_R, "P": kVK_ANSI_P, "S": kVK_ANSI_S, "G": kVK_ANSI_G]
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let h = Unmanaged<HotKeys>.fromOpaque(me!).takeUnretainedValue(), n = Int(id.id)
            DispatchQueue.main.async { if h.actions.indices.contains(n) { h.actions[n]() } }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        for (i, k) in keys.enumerated() {
            guard let c = codes[k.0] else { continue }; var r: EventHotKeyRef?
            RegisterEventHotKey(UInt32(c), UInt32(controlKey | shiftKey), EventHotKeyID(signature: 0x5143_5354, id: UInt32(i)), GetApplicationEventTarget(), 0, &r); refs.append(r)
        }
    }
    deinit { refs.forEach { if let r = $0 { UnregisterEventHotKey(r) } }; if let h = handler { RemoveEventHandler(h) } }
}
