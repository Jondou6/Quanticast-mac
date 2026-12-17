import Carbon.HIToolbox
import Foundation

/// Control-Shift-R and Control-Shift-P from any app. These need no extra permission.
final class HotKeys {
    private let actions: [UInt32: () -> Void]
    private var handler: EventHandlerRef?, refs: [EventHotKeyRef?] = []
    init(record: @escaping () -> Void, pause: @escaping () -> Void) {
        actions = [1: record, 2: pause]
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let h = Unmanaged<HotKeys>.fromOpaque(me!).takeUnretainedValue(), n = id.id
            DispatchQueue.main.async { h.actions[n]?() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        for (id, key) in [(UInt32(1), kVK_ANSI_R), (UInt32(2), kVK_ANSI_P)] {
            var r: EventHotKeyRef?
            RegisterEventHotKey(UInt32(key), UInt32(controlKey | shiftKey), EventHotKeyID(signature: 0x5143_5354, id: id), GetApplicationEventTarget(), 0, &r); refs.append(r)
        }
    }
    deinit { refs.forEach { if let r = $0 { UnregisterEventHotKey(r) } }; if let h = handler { RemoveEventHandler(h) } }
}
