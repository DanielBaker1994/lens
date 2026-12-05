import Carbon
import LensCore

/// System-wide hotkeys via Carbon RegisterEventHotKey: fires whatever app is in front, needs no permission.
/// Usage: `try Hotkey.register("hyper+space") { … }` (main thread). -9878 = another app holds the key.
@MainActor
enum Hotkey {
    private static var callbacks: [UInt32: () -> Void] = [:]
    private static var refs: [EventHotKeyRef] = []
    private static var installed = false
    private static let signature: OSType = 0x6C_65_6E_73   // 'lens'

    struct Failure: Error, CustomStringConvertible { let description: String }

    static func register(_ spec: String, _ callback: @escaping () -> Void) throws {
        let (code, mods) = try HotkeySpec.parse(spec)
        if !installed {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let st = InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
                var id = EventHotKeyID()
                let st = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                guard st == noErr, id.signature == 0x6C_65_6E_73 else { return OSStatus(eventNotHandledErr) }
                let key = id.id
                MainActor.assumeIsolated { Hotkey.callbacks[key]?() }
                return noErr
            }, 1, &type, nil, nil)
            guard st == noErr else { throw Failure(description: "InstallEventHandler failed (\(st))") }
            installed = true
        }
        let id = UInt32(callbacks.count + 1)
        var ref: EventHotKeyRef?
        let st = RegisterEventHotKey(code, mods, EventHotKeyID(signature: signature, id: id), GetEventDispatcherTarget(), 0, &ref)
        guard st == noErr, let ref else {
            throw Failure(description: "RegisterEventHotKey \(spec) failed (\(st)\(st == -9878 ? ": taken by another app" : ""))")
        }
        callbacks[id] = callback
        refs.append(ref)
    }

    static func unregisterAll() {
        for r in refs { UnregisterEventHotKey(r) }
        refs.removeAll()
        callbacks.removeAll()
    }
}
