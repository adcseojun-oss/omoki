import Cocoa
import Carbon

// 전역 단축키 (Carbon). 손쉬운 사용 권한 없이 동작
final class Hotkey {
    static let shared = Hotkey()
    var onPress: (() -> Void)?
    private var ref: EventHotKeyRef?
    private var handlerInstalled = false

    func register(code: UInt32, mods: UInt32) -> Bool {
        installHandler()
        if let r = ref { UnregisterEventHotKey(r); ref = nil }
        var id = EventHotKeyID()
        id.signature = OSType(0x4F4D4B49) // 'OMKI'
        id.id = 1
        var newRef: EventHotKeyRef?
        let st = RegisterEventHotKey(code, mods, id, GetApplicationEventTarget(), 0, &newRef)
        if st != noErr { writeLog("단축키 등록 실패: \(st)"); return false }
        ref = newRef
        return true
    }

    private func installHandler() {
        if handlerInstalled { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ -> OSStatus in
            DispatchQueue.main.async { Hotkey.shared.onPress?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
