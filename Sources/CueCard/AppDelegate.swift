import AppKit
import CueCore

/// 앱이 켜지고 꺼질 때 할 일. 창, 단축키, 원격 명령, 점검, 숨김 지킴이를 잇는다.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var card: CardController?
    private var exitTimer: Timer?
    private var testTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let state = AppState.shared
        let card = CardController(state: state)
        self.card = card

        // 단축키를 먼저 등록한다. 잠금 키가 살아 있는지 알아야 잠금을 허락할 수 있다.
        let hotkeys = Hotkeys.registerAll()
        state.setHotkeys(failures: hotkeys.failures, lockOK: hotkeys.lockOK)

        state.bootstrap(card: card)
        Remote.listen(Remote.commandName) { text in
            guard let command = Command(rawValue: text) else { return }      // 모르는 말은 버린다
            AppState.shared.perform(command)
        }
        Preflight.shared.start(card: card)

        // 여기까지 오면 창은 녹화 숨김으로 태어나 있다(Entry 에서 CaptureShield 를 먼저 걸었다).
        card.showFirst()
        Watchdog.shared.start(card: card)

        // 시험용: CUECARD_EXIT_AFTER=<초> 가 있으면 그 뒤에 스스로 꺼진다.
        if let text = ProcessInfo.processInfo.environment["CUECARD_EXIT_AFTER"], let seconds = Double(text), seconds > 0 {
            exitTimer = Timer.after(seconds) { NSApplication.shared.terminate(nil) }
        }
        // 시험용: CUECARD_TEST_HUMAN=<초> 뒤에 사람 점검을 시작한다(자동 시험은 '점검' 단추를 누를 수 없어서).
        if let text = ProcessInfo.processInfo.environment["CUECARD_TEST_HUMAN"], let seconds = Double(text), seconds > 0 {
            testTimer = Timer.after(seconds) { AppState.shared.startHumanCheck() }
        }
        // 시험용: CUECARD_TEST_VOICE=1 이면 켜자마자 음성 넘김을 시작한다.
        if ProcessInfo.processInfo.environment["CUECARD_TEST_VOICE"] == "1" { state.perform(.voice) }
        DebugLog.write("launched pid=\(ProcessInfo.processInfo.processIdentifier) app=\(type(of: NSApplication.shared)) policy=\(NSApp.activationPolicy().rawValue) active=\(NSApp.isActive) hotkeyFailures=\(hotkeys.failures.count)")
        if DebugLog.on {
            _ = Timer.after(0.6) {
                DebugLog.write("after 0.6s active=\(NSApp.isActive) front=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "?") key=\(NSApp.keyWindow != nil) windows=\(NSApp.windows.count)")
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Preflight.shared.cancelAll()                    // 대조 띠와 노출을 남기지 않는다
        ScriptLibrary.closePicker()
        Watchdog.shared.stop()
        Hotkeys.unregisterAll()
        Remote.stopListening()
        card?.savePosition()
        AppState.shared.shutdown()
    }

    /// 카드를 숨겨도 앱은 켜져 있다. 단축키로 다시 부른다.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Finder 에서 앱을 한 번 더 열면 카드를 되찾는다.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        AppState.shared.perform(.show)
        return false
    }

    /// 대본 파일을 앱 아이콘에 끌어다 놓았을 때.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !AppState.shared.locked, let url = urls.first(where: { ScriptLibrary.isScript($0) }) else { return }
        AppState.shared.open(url)
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
}
