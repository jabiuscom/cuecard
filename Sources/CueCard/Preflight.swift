import AppKit
import CueCore

// 방송 전 점검 두 가지.
//  1. 사람 점검: 카드를 분홍으로 칠하고, 바로 아래에 일부러 녹화에 보이는 초록 띠를 띄운다.
//     OBS 미리보기에 초록은 보이고 분홍은 안 보이면 숨김이 되는 것이다.
//  2. 도구 점검: cuecard-verify 가 알림으로 시키는 대로 카드를 한 가지 색으로 칠하고, 화면을 직접 찍어 확인한다.
// 어느 쪽이든 점검 중에는 대본 글자를 그리지 않는다.

/// 점검 통과 기록. macOS, OBS, 앱 가운데 하나라도 판이 바뀌면 다시 점검해야 한다.
struct Stamp: Equatable {
    let os: String
    let obs: String
    let app: String

    static var current: Stamp { Stamp(os: osBuild(), obs: obsVersion(), app: AppInfo.version) }

    static var stored: Stamp? {
        guard let os = Prefs.string(.stampOS), let obs = Prefs.string(.stampOBS), let app = Prefs.string(.stampApp) else { return nil }
        return Stamp(os: os, obs: obs, app: app)
    }

    func save() {
        Prefs.set(os, .stampOS); Prefs.set(obs, .stampOBS); Prefs.set(app, .stampApp)
    }

    static func clear() {
        Prefs.set(nil, .stampOS); Prefs.set(nil, .stampOBS); Prefs.set(nil, .stampApp)
    }

    /// macOS 빌드 번호. 예: 26C62
    private static func osBuild() -> String {
        var size = 0
        guard sysctlbyname("kern.osversion", nil, &size, nil, 0) == 0, size > 0 else { return "모름" }
        var buffer = [CChar](repeating: 0, count: size + 1)
        guard sysctlbyname("kern.osversion", &buffer, &size, nil, 0) == 0 else { return "모름" }
        return String(cString: buffer)
    }

    /// 설치된 OBS 의 판. 없으면 "없음".
    private static func obsVersion() -> String {
        let plist = URL(fileURLWithPath: "/Applications/OBS.app/Contents/Info.plist")
        return (NSDictionary(contentsOf: plist)?["CFBundleShortVersionString"] as? String) ?? "없음"
    }
}

/// 점검을 맡는다. 대조 띠와 노출 타이머가 점검보다 오래 남지 않게 지키는 것도 여기 일이다.
@MainActor
final class Preflight {
    static let shared = Preflight()
    private init() {}

    private weak var card: CardController?
    private var state: AppState { AppState.shared }

    // 사람 점검
    private var strip: NSPanel?
    private var humanTimer: Timer?
    private var followers: [NSObjectProtocol] = []

    // 도구 점검
    private var patternTimer: Timer?
    private var patternSince: Date?
    private var exposeWait: Timer?
    private var exposeTimer: Timer?
    private var exposeDeadline: Date?

    static let humanSeconds: TimeInterval = 20
    static let stripHeight: CGFloat = 44

    /// 앱을 켤 때 한 번. 점검 도구의 말을 듣기 시작한다.
    func start(card: CardController) {
        self.card = card
        refreshStamp()
        Remote.listen(Remote.verifyName) { text in Preflight.shared.handle(text) }
    }

    /// 잠금, 숨김, 종료 때 부른다. 점검에 딸린 것을 모두 걷는다.
    func cancelAll() {
        finishHuman(passed: nil)
        endPattern()
    }

    // MARK: 통과 기록

    func refreshStamp() {
        state.setStampCurrent(Stamp.stored == Stamp.current)
        state.setCheckFailed(Prefs.int(.checkFailed) == 1)
    }

    private func writeStamp() {
        Stamp.current.save()
        Prefs.set(nil, .checkFailed)
        state.setCheckFailed(false)
        state.setStampCurrent(true)
    }

    private func clearStamp() {
        Stamp.clear()
        state.setStampCurrent(false)
    }

    private func recordFailure() {
        clearStamp()
        Prefs.set(1, .checkFailed)
        state.setCheckFailed(true)
    }

    // MARK: 사람 점검

    func startHuman() {
        guard card != nil, !state.locked else { return }
        if case .tool = state.checkMode { return }               // 도구 점검이 쓰는 중
        closeStrip()
        state.showForCheck()
        state.setCheckMode(.human(endsAt: Date().addingTimeInterval(Self.humanSeconds)))
        card?.fitNow()                                           // 분홍 카드가 그려진 다음에 띠를 그 아래에 붙인다
        openStrip()
        humanTimer?.invalidate()
        humanTimer = Timer.after(Self.humanSeconds) {
            Preflight.shared.finishHuman(passed: nil)
            AppState.shared.say(tr("점검 시간이 지났습니다. 점검을 다시 눌러 주세요."))
        }
    }

    /// passed: true 통과, false 보였음, nil 취소·시간 초과.
    func finishHuman(passed: Bool?) {
        humanTimer?.invalidate(); humanTimer = nil
        closeStrip()                                             // 어떤 경우에도 띠는 여기서 사라진다
        guard case .human = state.checkMode else { return }
        state.setCheckMode(.off)
        switch passed {
        case .some(true):
            writeStamp()
            state.say(tr("점검 통과"))
        case .some(false):
            recordFailure()
            state.say(tr("녹화에 보입니다. 창을 녹화하지 않는 모니터로 옮기세요."))
        case .none:
            break
        }
    }

    /// 초록 띠도 안 보였다. OBS 가 이 모니터를 찍고 있지 않은 것이라 통과도 실패도 아니다. 기록은 그대로 둔다.
    func finishHumanInconclusive() {
        guard case .human = state.checkMode else { return }
        finishHuman(passed: nil)
        state.say(tr("점검하지 못했습니다. OBS 미리보기에 이 모니터가 보이게 한 뒤 다시 눌러 주세요."))
    }

    /// 초록 대조 띠. 일부러 녹화에 보이게 둔 단 하나의 창이고, 글자는 없다.
    private func openStrip() {
        guard let card, strip == nil else { return }
        let panel = NSPanel(contentRect: stripFrame(), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        CaptureShield.exempt(panel)
        panel.sharingType = .readOnly                            // 대조용: 이 띠는 OBS 에 보여야 한다
        panel.title = ""
        panel.level = card.panel.level
        panel.collectionBehavior = card.panel.collectionBehavior
        panel.isOpaque = true
        panel.backgroundColor = NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.animationBehavior = .none
        panel.isExcludedFromWindowsMenu = true
        strip = panel
        panel.orderFrontRegardless()
        // 카드가 움직이거나 높이가 바뀌면 띠도 따라간다. 카드 창이 바뀌어도 따라가도록 그때그때 지금의 카드 창인지 본다.
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
            followers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { note in
                MainActor.assumeIsolated { Preflight.shared.followCard(note.object as? NSWindow) }
            })
        }
    }

    private func closeStrip() {
        for follower in followers { NotificationCenter.default.removeObserver(follower) }
        followers.removeAll()
        guard let panel = strip else { return }
        strip = nil
        panel.orderOut(nil)
        panel.sharingType = .none
        CaptureShield.unexempt(panel)
        panel.close()
    }

    private func followCard(_ moved: NSWindow?) {
        guard let strip, let card, moved === card.panel else { return }
        strip.setFrame(stripFrame(), display: true)
    }

    /// 카드 바로 아래, 같은 너비. 화면 아래로 넘치면 카드 위에 둔다.
    private func stripFrame() -> NSRect {
        guard let card else { return .zero }
        let frame = card.panel.frame
        var y = frame.minY - Self.stripHeight
        if let screen = card.panel.screen?.frame, y < screen.minY { y = frame.maxY }
        return NSRect(x: frame.minX, y: y, width: frame.width, height: Self.stripHeight)
    }

    // MARK: 도구 점검 (cuecard-verify 와 주고받는 말)

    private func reply(_ text: String) { Remote.post(Remote.replyName, text) }

    private func handle(_ text: String) {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        switch parts.first ?? "" {
        case "ping":
            reply("pong:\(AppInfo.version):\(ProcessInfo.processInfo.processIdentifier):\(card?.windowNumber ?? 0):\(state.locked ? 1 : 0)")
        case "pattern-on":
            patternOn(parts)
        case "pattern-off":
            endPattern()
            reply("pattern-off")
        case "expose":
            expose(parts)
        case "stamp":
            writeStamp()
            reply("stamped")
        case "state":
            reply(state.debugLine)                               // 시험이 상태를 읽는 길. 대본 글자는 담지 않는다
        default:
            break                                                // 모르는 말은 못 들은 것으로 한다
        }
    }

    /// "pattern-on:RRGGBB:초" 카드를 그 색으로 가득 칠한다. 글자는 하나도 그리지 않는다.
    private func patternOn(_ parts: [String]) {
        guard !state.locked else { reply("pattern-refused:locked"); return }
        guard parts.count == 3, parts[1].count == 6, let rgb = UInt32(parts[1], radix: 16), let asked = Double(parts[2]), asked > 0, let card else {
            reply("pattern-refused:format"); return
        }
        finishHuman(passed: nil)
        endExposure()
        state.setCheckMode(.tool(rgb: rgb, exposed: false))
        state.showForCheck()
        card.fitNow()
        patternSince = Date()
        patternTimer?.invalidate()
        patternTimer = Timer.after(min(asked, 30)) { Preflight.shared.endPattern() }
        reply("pattern-on:\(card.windowNumber)")
    }

    private func endPattern() {
        endExposure()                                            // 먼저 숨기고, 그다음에 대본을 다시 그린다
        patternTimer?.invalidate(); patternTimer = nil
        patternSince = nil
        if case .tool = state.checkMode { state.setCheckMode(.off) }
    }

    /// "expose:초" 색만 칠한 카드를 잠깐(길어야 3초) 녹화에 보이게 한다.
    /// 점검 도구가 '보이는 것은 정말 보인다'를 확인해야 '안 보인다'는 결과를 믿을 수 있기 때문이다.
    private func expose(_ parts: [String]) {
        guard parts.count == 2, let asked = Double(parts[1]), asked > 0 else { reply("expose-refused:format"); return }
        if let reason = exposeBlocker() { reply("expose-refused:" + reason); return }
        guard exposeWait == nil, exposeTimer == nil else { reply("expose-refused:busy"); return }
        let seconds = min(asked, 3)
        // 색이 화면에 그려질 시간을 준다. 무늬를 켠 직후라면 0.3초가 찰 때까지 기다린다.
        let wait = max(0, 0.3 - Date().timeIntervalSince(patternSince ?? .distantPast))
        exposeWait = Timer.after(wait) { Preflight.shared.beginExposure(seconds) }
    }

    /// 노출하면 안 되는 까닭. 없으면 nil.
    private func exposeBlocker() -> String? {
        guard card != nil else { return "no-window" }
        if state.locked { return "locked" }
        guard case .tool = state.checkMode else { return "no-pattern" }
        if !state.visible { return "hidden" }
        return nil
    }

    private func beginExposure(_ seconds: TimeInterval) {
        exposeWait = nil
        if let reason = exposeBlocker() { reply("expose-refused:" + reason); return }
        guard let card, case .tool(let rgb, _) = state.checkMode else { return }
        card.fitNow()                                            // 색 카드가 그려진 것을 확인하고 나서 드러낸다
        state.setCheckMode(.tool(rgb: rgb, exposed: true))
        exposeDeadline = Date().addingTimeInterval(seconds)
        card.panel.setExposedForCheck(true)
        exposeTimer = Timer.after(seconds) { Preflight.shared.endExposure() }
        reply("expose-on")
    }

    /// 카드를 다시 녹화 숨김으로. 몇 번을 불러도 괜찮다. 답은 "expose-off:<새 창 번호>".
    private func endExposure() {
        exposeWait?.invalidate(); exposeWait = nil
        exposeTimer?.invalidate(); exposeTimer = nil
        exposeDeadline = nil
        let wasExposed = card?.panel.isExposed ?? false
        card?.panel.setExposedForCheck(false)
        if case .tool(let rgb, true) = state.checkMode { state.setCheckMode(.tool(rgb: rgb, exposed: false)) }
        if wasExposed {
            // 드러냈던 창은 버리고 새 창(처음부터 숨김)으로 바꾼다. 점검 도구가 따라오도록 새 창 번호를 알려 준다.
            card?.replacePanel()
            reply("expose-off:\(card?.windowNumber ?? 0)")
        }
    }

    /// 지킴이가 0.25초마다 부른다. 타이머가 어떤 까닭으로든 늦으면 여기서 되돌린다.
    func restoreIfOverdue() {
        if let deadline = exposeDeadline, Date() > deadline.addingTimeInterval(0.3) { endExposure(); return }
        if exposeDeadline == nil, card?.panel.isExposed == true { endExposure() }
    }
}
