import AppKit
import CueCore

/// 숨김 지킴이. 0.25초마다 창 서버(화면을 실제로 그리는 쪽)에 물어서 이 앱의 창이 정말 녹화 숨김인지 본다.
/// 하나라도 아니면 AppState.shield 가 .breach 가 되고 화면은 대본 글자를 지운다. 괜찮아지면 저절로 돌아온다.
@MainActor
final class Watchdog {
    static let shared = Watchdog()
    private init() {}

    private var timer: Timer?
    private var updates: NSObjectProtocol?
    private var ticks = 0
    private weak var card: CardController?
    /// 카드 창만 '보임'으로 읽힌 채 이어진 횟수와, 그래서 창을 바꿔 끼워 본 횟수.
    private var staleTicks = 0
    private var heals = 0

    func start(card: CardController) {
        guard timer == nil else { return }
        self.card = card
        // 앱이 무언가를 처리할 때마다 한 번 훑는다.
        updates = NotificationCenter.default.addObserver(forName: NSApplication.didUpdateNotification, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { CaptureShield.sweep() }
        }
        let timer = Timer(timeInterval: 0.25, repeats: true) { _ in MainActor.assumeIsolated { Watchdog.shared.tick() } }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        if let updates { NotificationCenter.default.removeObserver(updates) }
        updates = nil
    }

    func tick() {
        CaptureShield.sweep()
        Preflight.shared.restoreIfOverdue()
        let now = read()
        AppState.shared.setShield(now.state)
        heal(now.state, cardOnly: now.cardOnly)
        ticks += 1
        if ticks % 120 == 0 { Preflight.shared.refreshStamp() }     // 30초마다: 앱이 켜진 동안 OBS 가 바뀌었을 수 있다
    }

    /// 창 서버가 말하는 지금 상태. 화면 녹화 권한이 없어도 읽을 수 있는 값만 본다.
    /// cardOnly 는 '보임'으로 읽힌 창이 카드 창 하나뿐이고, 그 창이 스스로는 숨김이라고 할 때 true.
    private func read() -> (state: ShieldState, cardOnly: Bool) {
        let pid = ProcessInfo.processInfo.processIdentifier
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return (fallback(reason: tr("숨김 상태를 읽지 못했습니다")), false)
        }
        let exposed = card.flatMap { $0.panel.isExposed ? $0.windowNumber : nil }
        var unknown = false
        var showing: [Int] = []
        for window in list {
            guard (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid else { continue }
            let number = (window[kCGWindowNumber as String] as? NSNumber)?.intValue ?? -1
            if CaptureShield.isExempt(windowNumber: number) || number == exposed { continue }
            guard let sharing = (window[kCGWindowSharingState as String] as? NSNumber)?.intValue else { unknown = true; continue }
            if sharing != 0 { showing.append(number) }
        }
        if !showing.isEmpty {
            let cardOnly = card.map { showing == [$0.windowNumber] && !$0.panel.isExposed && $0.panel.sharingType == .none } ?? false
            return (.breach(tr("녹화에 보일 수 있는 창이 있습니다")), cardOnly)
        }
        return (unknown ? fallback(reason: tr("숨김 상태를 읽지 못했습니다")) : .ok, false)
    }

    /// 카드 창이 스스로는 숨김인데 창 서버는 '보임'이라고 할 때, 창을 새로 만들어 바꿔 끼운다(새 창은 처음부터 숨김이다).
    /// 그동안에도 대본은 가려져 있다. 세 번 해도 안 되면 그만두고 '보일 수 있음'으로 남긴다.
    private func heal(_ state: ShieldState, cardOnly: Bool) {
        if state == .ok { staleTicks = 0; heals = 0; return }
        guard cardOnly else { staleTicks = 0; return }
        staleTicks += 1
        guard staleTicks >= 2, heals < 3, let card else { return }
        staleTicks = 0
        heals += 1
        card.replacePanel()
    }

    /// 창 서버 값을 못 읽었을 때: 앱이 아는 값이라도 본다. 그래도 확인했다고는 하지 않는다.
    private func fallback(reason: String) -> ShieldState {
        for window in NSApp.windows where window.isVisible && window.sharingType != .none {
            if CaptureShield.isExempt(window) { continue }
            if let panel = window as? CuePanel, panel.isExposed { continue }
            return .breach(tr("녹화에 보일 수 있는 창이 있습니다"))
        }
        return .unverified(reason)
    }
}
