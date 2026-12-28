import AppKit
import Carbon.HIToolbox
import CueCore

/// 단축키 한 줄. 설정 화면이 이 표를 그대로 보여 준다.
struct HotkeyRow {
    let command: Command
    /// 번역 표의 열쇠(한국어 이름).
    let name: String
    /// 키보드용. 예: "⌃⌥⌘↓"
    let keys: String
    /// 버튼 장치용 다른 키. 화살표·F키는 장치에서 안 먹을 수 있어 글자 키로 하나 더 둔다.
    let deckKeys: String
    /// 지금 언어로 된 이름.
    var title: String { tr(name) }
}

/// 등록하지 못한 단축키 하나.
struct HotkeyFailure: Equatable {
    let name: String
    let keys: String
    var label: String { tr(name) + " " + keys }
}

/// 전역 단축키. 다른 앱을 쓰는 중에도 먹는다. 권한이 필요 없는 옛 방식(Carbon)으로 등록한다.
enum Hotkeys {
    static let rows: [HotkeyRow] = [
        HotkeyRow(command: .next, name: "다음", keys: "⌃⌥⌘↓", deckKeys: "⌃⌥⌘]"),
        HotkeyRow(command: .prev, name: "이전", keys: "⌃⌥⌘↑", deckKeys: "⌃⌥⌘["),
        HotkeyRow(command: .nextSection, name: "다음 섹션", keys: "⌃⌥⌘→", deckKeys: "⌃⌥⌘="),
        HotkeyRow(command: .prevSection, name: "이전 섹션", keys: "⌃⌥⌘←", deckKeys: "⌃⌥⌘-"),
        HotkeyRow(command: .auto, name: "자동 넘김", keys: "⌃⌥⌘Space", deckKeys: "⌃⌥⌘P"),
        HotkeyRow(command: .voice, name: "음성 넘김", keys: "⌃⌥⌘V", deckKeys: "⌃⌥⌘V"),
        HotkeyRow(command: .hide, name: "카드 감추기/보이기", keys: "⌃⌥⌘H", deckKeys: "⌃⌥⌘H"),
        HotkeyRow(command: .restart, name: "처음으로", keys: "⌃⌥⌘0", deckKeys: "⌃⌥⌘0"),
        HotkeyRow(command: .lock, name: "방송 잠금", keys: "⌃⌥⌘C", deckKeys: "⌃⌥⌘C"),
    ]

    // MARK: 등록

    /// 모든 단축키 앞에 붙는 세 키.
    private static let prefix = "⌃⌥⌘"
    /// 표에 적힌 키 이름 → 키 번호.
    private static let keyCodes: [String: UInt32] = [
        "↓": 125, "↑": 126, "→": 124, "←": 123, "Space": 49, "]": 30, "[": 33, "=": 24, "-": 27, "P": 35, "H": 4, "0": 29, "C": 8, "V": 9,
    ]
    private static let signature: OSType = 0x43554543           // 'CUEC'
    @MainActor private static var refs: [EventHotKeyRef] = []
    @MainActor private static var commands: [UInt32: Command] = [:]
    @MainActor private static var handler: EventHandlerRef?

    /// 표의 두 열을 모두 등록한다(같은 키면 한 번만). 등록하지 못한 것의 이름과, 잠금 키가 살아 있는지를 돌려준다.
    /// 등록하지 못한 키는 누르면 녹화 중인 앱으로 들어가므로 화면에 빨갛게 알린다.
    @MainActor static func registerAll() -> (failures: [HotkeyFailure], lockOK: Bool) {
        unregisterAll()
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
            var pressed = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            guard status == noErr else { return status }
            let id = pressed.id
            // 메인으로 넘겨서, 단추를 눌렀을 때와 같은 함수를 부른다.
            DispatchQueue.main.async { MainActor.assumeIsolated { Hotkeys.fire(id) } }
            return noErr
        }, 1, &spec, nil, &handler)

        var failures: [HotkeyFailure] = []
        var working: Set<Command> = []
        var id: UInt32 = 1
        for row in rows {
            var seen: Set<String> = []
            for keys in [row.keys, row.deckKeys] where seen.insert(keys).inserted {
                let label = HotkeyFailure(name: row.name, keys: keys)
                id += 1
                guard installed == noErr, keys.hasPrefix(prefix), let code = keyCodes[String(keys.dropFirst(prefix.count))] else {
                    failures.append(label); continue
                }
                var ref: EventHotKeyRef?
                let status = RegisterEventHotKey(code, UInt32(controlKey | optionKey | cmdKey), EventHotKeyID(signature: signature, id: id),
                                                 GetEventDispatcherTarget(), 0, &ref)
                if status == noErr, let ref {
                    refs.append(ref); commands[id] = row.command; working.insert(row.command)
                } else {
                    failures.append(label)
                }
            }
        }
        return (failures, working.contains(.lock))
    }

    /// 앱을 끌 때 부른다.
    @MainActor static func unregisterAll() {
        for ref in refs { UnregisterEventHotKey(ref) }
        refs.removeAll(); commands.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }

    @MainActor private static func fire(_ id: UInt32) {
        guard let command = commands[id] else { return }
        AppState.shared.perform(command)
    }
}
