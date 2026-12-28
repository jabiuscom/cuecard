import AppKit
import CueCore

// 앱의 모든 동작이 여기를 거친다. 단축키, 창 안 단추, --send 가 같은 함수를 부른다.
// (계약: 아래 이름과 타입은 화면 쪽 코드가 그대로 쓴다.)

/// 음성 넘김의 상태.
enum VoiceState: Equatable {
    case off, starting
    /// 듣는 중. waiting 이면 큐를 다 읽었고 다음 큐의 첫마디를 기다린다.
    case on(waiting: Bool)
}

/// 카드 위에 덮어 보이는 화면. 따로 창을 띄우지 않는다(띄우면 녹화에 찍힌다).
enum Overlay: Equatable { case none, scripts, sections, settings }

/// 녹화 숨김 상태.
enum ShieldState: Equatable {
    /// 이 앱의 모든 창이 녹화 숨김이다.
    case ok
    /// 확인하지 못함. 이유를 적는다.
    case unverified(String)
    /// 녹화에 보일 수 있는 창이 있다. 대본 글자를 지운다.
    case breach(String)
}

/// 점검 무늬.
enum CheckMode: Equatable {
    case off
    /// 사람이 OBS 미리보기를 보는 점검. 카드는 분홍, 아래에 초록 대조 띠.
    case human(endsAt: Date)
    /// cuecard-verify 가 시킨 점검. 카드를 이 색(0xRRGGBB)으로 가득 칠하고 글자는 그리지 않는다. exposed 는 일부러 잠깐 녹화에 보이게 한 상태.
    case tool(rgb: UInt32, exposed: Bool)
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    // MARK: 대본
    @Published private(set) var script: Script = .empty
    @Published private(set) var scriptURL: URL?
    /// 열어 둔 파일이 사라졌다. 읽어 둔 대본은 그대로 쓴다.
    @Published private(set) var fileMissing = false
    /// 지금 큐. script.cues.count 이면 끝 카드.
    @Published private(set) var index = 0

    // MARK: 진행
    @Published private(set) var autoOn = false
    /// 말을 듣고 넘기기.
    @Published private(set) var voice: VoiceState = .off
    /// 첫 '다음'에서 시계가 돈다.
    @Published private(set) var startedAt: Date?
    /// 끝 카드에서 멈춘 시간.
    @Published private(set) var finishedElapsed: TimeInterval?

    // MARK: 창
    /// 방송 잠금. 클릭이 창을 지나가고 단추 줄이 사라진다.
    @Published private(set) var locked = false
    @Published private(set) var visible = true
    /// 잠금 중에는 덮는 화면을 열 수 없다.
    @Published var overlay: Overlay = .none { didSet { if live, locked, overlay != .none { overlay = .none } } }
    /// 창 안에 잠깐 보이는 알림. 소리와 알림창 대신 쓴다.
    @Published private(set) var message: String?
    /// 카드가 가질 수 있는 가장 큰 높이. 창 담당이 화면 크기에 맞춰 정한다.
    @Published private(set) var maxCardHeight: CGFloat = 800

    // MARK: 숨김 지키기
    @Published private(set) var shield: ShieldState = .unverified(tr("확인 전"))
    /// 지금의 macOS·OBS·앱 판에서 점검을 통과한 적이 있는가.
    @Published private(set) var stampCurrent = false
    /// 마지막 점검에서 카드가 녹화에 보였다. 다시 통과할 때까지 빨간 표시로 남긴다.
    @Published private(set) var checkFailed = false
    /// 등록하지 못한 단축키 이름. 비어 있지 않으면 그 키는 녹화 중인 앱으로 들어간다.
    @Published private(set) var hotkeyFailures: [HotkeyFailure] = []
    @Published private(set) var checkMode: CheckMode = .off

    // MARK: 설정 (바꾸면 저장된다)
    /// 읽을 말 글자 크기. 24...48
    @Published var fontSize: Double = 34 {
        didSet { let v = Self.clamp(fontSize, 24, 48, or: 34); if v != fontSize { fontSize = v }; save(v, .fontSize) }
    }
    /// 카드 바탕 불투명도. 0.6...1.0
    @Published var opacity: Double = 0.9 {
        didSet { let v = Self.clamp(opacity, 0.6, 1.0, or: 0.9); if v != opacity { opacity = v }; save(v, .opacity) }
    }
    /// 자동 넘김 속도, 분당 글자 수. 180...400
    @Published var charsPerMinute: Int = 280 {
        didSet {
            let v = min(max(charsPerMinute, 180), 400)
            if v != charsPerMinute { charsPerMinute = v }
            save(v, .charsPerMinute)
            if v != oldValue { scheduleAuto() }
        }
    }
    /// 다음 큐 미리보기 개수. 0...2
    @Published var previewCount: Int = 1 {
        didSet { let v = min(max(previewCount, 0), 2); if v != previewCount { previewCount = v }; save(v, .previewCount) }
    }

    /// 화면 언어. nil 이면 macOS 언어를 따른다.
    @Published var language: Lang? {
        didSet {
            guard live, language != oldValue else { return }
            Prefs.set(language?.rawValue, .language)
            L10n.lang = language ?? .system
            // 대본 알림은 읽을 때 글로 만들어 두므로, 새 언어로 다시 만든다. 큐와 보던 자리는 그대로다.
            if let lastData, let url = scriptURL, let text = ScriptParser.decode(lastData) {
                script.warnings = ScriptParser.parse(text: text, fileName: url.lastPathComponent).warnings
            }
            if message != nil { clearMessage() }
        }
    }

    private init() {}

    // MARK: 계산
    var hasScript: Bool { !script.cues.isEmpty }
    var isAtEnd: Bool { hasScript && index >= script.cues.count }
    var currentCue: Cue? { script.cues.indices.contains(index) ? script.cues[index] : nil }
    var upcomingCues: [Cue] { Array(script.cues.dropFirst(index + 1).prefix(previewCount)) }
    var sectionTitle: String? { currentCue?.section.flatMap { script.sections.indices.contains($0) ? script.sections[$0].title : nil } }
    var isFirstCueOfSection: Bool { currentCue?.section.map { script.sections.indices.contains($0) && script.sections[$0].firstCue == index } ?? false }
    /// 대본의 @속도 가 있으면 그것, 없으면 설정값.
    var effectiveCPM: Int { script.charsPerMinute ?? charsPerMinute }
    /// 숨김이 깨졌으면 true. 화면은 대본 글자를 그리지 않는다.
    var scriptBlanked: Bool { if case .breach = shield { return true } else { return false } }
    func elapsed(at now: Date) -> TimeInterval { finishedElapsed ?? startedAt.map { now.timeIntervalSince($0) } ?? 0 }
    var remainingEstimate: TimeInterval { Pacing.estimate(script, cpm: effectiveCPM, from: index) }

    // MARK: 안에서만 쓰는 것
    /// 카드 창. 그림 파일로 찍어 볼 때는 없다.
    private weak var card: CardController?
    /// 앱으로 켜졌을 때만 true. 그림만 찍을 때(preview)는 설정을 저장하지 않고, 넣어 준 값을 그대로 둔다.
    private var live = false
    /// 잠금 단축키가 등록됐는가. 안 됐으면 잠그지 않는다(풀 길이 없다).
    private var lockHotkeyOK = false
    private var watcher: ScriptWatcher?
    /// 마지막으로 읽은 파일 내용. 같은 내용이면 다시 읽었다고 알리지 않는다.
    private var lastData: Data?
    private var autoTimer: Timer?
    private var messageTimer: Timer?
    /// 감추기 단추를 누른 뒤 안내를 읽을 시간.
    private var hideTimer: Timer?

    // MARK: 동작
    func perform(_ c: Command) {
        switch c {
        case .next, .prev, .nextSection, .prevSection: step(c)
        case .restart: restart()
        case .auto: toggleAuto()
        case .voice: toggleVoice()
        case .hide: setVisible(!visible)
        case .show: showAndUnlock()
        case .lock: setLocked(!locked)
        case .bigger: fontSize = min(fontSize + 2, 48)
        case .smaller: fontSize = max(fontSize - 2, 24)
        case .reload: reload()
        case .quit: quit()
        }
    }

    func open(_ url: URL) { load(url, remember: true) }

    /// 파일 고르는 창. 녹화 숨김으로 띄운다. 잠금 중에는 열지 않는다.
    func pickFile() {
        guard !locked, let card else { return }
        ScriptLibrary.pick(above: card.panel) { url in AppState.shared.open(url) }
    }

    /// 기본 편집기로 대본 파일을 연다.
    func editScript() {
        guard !locked else { return }
        guard let url = scriptURL else { say(tr("열어 둔 대본이 없습니다")); return }
        if !NSWorkspace.shared.open(url) { say(tr("편집기를 열지 못했습니다")) }
    }

    /// 대본 폴더를 Finder 로 연다.
    func revealLibrary() {
        guard !locked else { return }
        try? FileManager.default.createDirectory(at: ScriptLibrary.folder, withIntermediateDirectories: true)
        if !NSWorkspace.shared.open(ScriptLibrary.folder) { say(tr("대본 폴더를 열지 못했습니다")) }
    }

    /// 대본 폴더(~/Movies/CueCard)의 .txt·.md 파일. 최근에 고친 것부터.
    func libraryFiles() -> [URL] { ScriptLibrary.files() }

    func jump(to cue: Int) {
        guard hasScript else { return }
        if overlay != .none { overlay = .none }
        move(to: cue)
    }

    /// 창을 메인 화면 위쪽 가운데(카메라 아래)로 되돌린다.
    func resetPosition() { card?.resetPosition() }

    func startHumanCheck() {
        guard !locked else { return }
        if overlay != .none { overlay = .none }
        Preflight.shared.startHuman()
    }

    /// passed: true 통과, false 보였음, nil 취소·시간 초과.
    func finishHumanCheck(passed: Bool?) { Preflight.shared.finishHuman(passed: passed) }

    /// 초록 띠조차 안 보여 판단할 수 없을 때.
    func finishHumanCheckInconclusive() { Preflight.shared.finishHumanInconclusive() }

    func quit() { NSApplication.shared.terminate(nil) }

    // MARK: 넘기기

    private func step(_ c: Command) {
        guard hasScript else { say(tr("대본이 없습니다. '대본'을 눌러 여세요.")); return }
        var playhead = Playhead(index: index)
        guard playhead.apply(c, in: script) else { return }
        if c == .next, startedAt == nil { startedAt = Date() }       // 첫 '다음'에서 시계가 돈다
        move(to: playhead.index)
    }

    /// 자리를 옮기고, 끝 카드 드나들기와 자동 넘김 시간을 챙긴다.
    private func move(to target: Int) {
        let new = min(max(target, 0), script.cues.count)
        guard new != index else { return }
        index = new
        if isAtEnd {
            finishedElapsed = startedAt.map { Date().timeIntervalSince($0) } ?? 0
            setAuto(false)
            stopVoice()
        } else {
            if finishedElapsed != nil { finishedElapsed = nil }       // 끝 카드에서 돌아오면 시계가 이어서 돈다
            scheduleAuto()
            voiceCueChanged()
        }
    }

    private func restart() {
        if index != 0 { index = 0 }
        startedAt = nil
        finishedElapsed = nil
        setAuto(false)
        voiceCueChanged()                                            // 다시 찍을 때 음성 넘김을 또 켜지 않아도 되게 계속 듣는다
    }

    // MARK: 자동 넘김

    private func toggleAuto() {
        if autoOn { setAuto(false); return }
        guard hasScript else { say(tr("대본이 없습니다. '대본'을 눌러 여세요.")); return }
        guard !isAtEnd else { return }
        stopVoice()
        if startedAt == nil { startedAt = Date() }
        setAuto(true)
    }

    private func setAuto(_ on: Bool) {
        if autoOn != on { autoOn = on }
        scheduleAuto()
    }

    /// 지금 큐를 읽는 데 걸릴 시간 뒤에 다음으로 넘긴다. 지시가 있는 큐에서는 진행자가 '다음'을 누를 때까지 기다린다.
    private func scheduleAuto() {
        autoTimer?.invalidate(); autoTimer = nil
        guard autoOn, let cue = currentCue, !cue.waitsForPresenter else { return }
        var seconds = Pacing.seconds(for: cue, cpm: effectiveCPM)
        if !seconds.isFinite || seconds < 0.2 { seconds = 1.5 }       // 읽을 말도 쉼도 없는 큐가 휙 지나가지 않게
        autoTimer = Timer.after(seconds) { AppState.shared.autoAdvance() }
    }

    private func autoAdvance() {
        autoTimer = nil
        guard autoOn else { return }
        step(.next)
    }

    // MARK: 음성 넘김

    private var listener: VoiceListener?
    private var follower = VoiceFollower()
    /// 쉼이 끝나기를 기다리는 시간.
    private var voiceTimer: Timer?

    private func toggleVoice() {
        if voice != .off { stopVoice(); return }
        guard hasScript else { say(tr("대본이 없습니다. '대본'을 눌러 여세요.")); return }
        guard !isAtEnd else { return }
        setAuto(false)                                               // 둘이 함께 넘기면 두 칸씩 간다
        startListening(announce: true)
    }

    private func startListening(announce: Bool) {
        listener?.stop()
        voice = .starting
        follower.clearHeard()
        voiceCueChanged()
        // 멈춘 듣기가 뒤늦게 보낸 것이 섞이지 않게, 듣기마다 새로 만든다.
        let listener = VoiceListener { event in AppState.shared.voiceEvent(event, announce: announce) }
        self.listener = listener
        listener.start(script: script)
    }

    private func stopVoice() {
        voiceTimer?.invalidate(); voiceTimer = nil
        listener?.stop(); listener = nil
        if voice != .off { voice = .off }
    }

    /// 자리가 바뀌었거나 대본이 바뀌었다. 이제부터 듣는 말은 이 큐의 것이다.
    private func voiceCueChanged() {
        voiceTimer?.invalidate(); voiceTimer = nil
        guard voice != .off else { return }
        follower.begin(index, in: script)
        // 쉼만 있는 큐는 들을 말이 없다. 그만큼 쉬고 넘긴다.
        if follower.finished { finishVoiceCue() }
        showVoiceState()
    }

    private func voiceEvent(_ event: VoiceListener.Event, announce: Bool) {
        guard voice != .off else { return }
        switch event {
        case .downloading: say(tr("음성 인식 파일을 받는 중입니다. 이 언어를 처음 쓸 때 한 번만 받습니다."))
        case .ready(let name):
            voice = .on(waiting: false)
            voiceCueChanged()
            if announce { say(tr("마이크 '%1' 로 듣습니다. 소리는 이 맥 밖으로 나가지 않습니다.", name)) }
        case .settled(let text):
            follower.settle(text)
            voiceMove(follower.hear(""))
        case .draft(let text):
            voiceMove(follower.hear(text))
        case .quiet(let seconds):
            voiceMove(follower.quiet(for: seconds))
        case .interrupted:
            listener?.stop(); listener = nil
            voice = .starting
            voiceTimer?.invalidate()
            voiceTimer = Timer.after(0.5) {                          // 새 마이크로 이어서 듣는다
                AppState.shared.voiceTimer = nil
                if AppState.shared.voice != .off { AppState.shared.startListening(announce: true) }
            }
        case .failed(let text):
            stopVoice()
            say(text)
        }
    }

    private func voiceMove(_ move: VoiceFollower.Move?) {
        guard let move, case .on = voice else { return }
        DebugLog.write("voice \(move) at index=\(index) t=\(String(format: "%.2f", Date().timeIntervalSince1970))")
        if startedAt == nil { startedAt = Date() }
        switch move {
        case .finished: finishVoiceCue()
        case .jump(let target): self.move(to: target)
        }
        showVoiceState()
    }

    /// 읽을 말을 다 읽었다. 지시가 있으면 하던 일을 마칠 때까지 두고, 다음 큐의 첫마디가 들리면 넘긴다.
    private func finishVoiceCue() {
        guard case .on = voice, let cue = currentCue, !cue.waitsForPresenter else { return }
        let pause = cue.pauseSeconds
        // 읽을 말도 지시도 쉼도 없는 큐(연기 메모뿐)는 진행자를 기다린다.
        guard cue.hasSpoken || pause > 0 else { return }
        if pause <= 0 { step(.next); return }
        voiceTimer = Timer.after(pause) {
            AppState.shared.voiceTimer = nil
            if AppState.shared.voice != .off { AppState.shared.step(.next) }
        }
    }

    private func showVoiceState() {
        guard case .on = voice else { return }
        let new = VoiceState.on(waiting: follower.finished && voiceTimer == nil)
        if voice != new { voice = new }
    }

    // MARK: 보이기, 잠금

    private func setVisible(_ on: Bool) {
        cancelPendingHide()
        if on {
            visible = true
            card?.show()
        } else {
            Preflight.shared.cancelAll()
            ScriptLibrary.closePicker()
            visible = false
            card?.hide()
        }
    }

    /// 단추로 카드를 감출 때. Dock 아이콘이 없으므로, 다시 보이는 방법을 먼저 알려 주고 2초 뒤에 감춘다.
    func hideFromButton() {
        guard visible, !locked, hideTimer == nil else { return }
        let row = Hotkeys.rows.first { $0.command == .hide }
        let keys = row?.keys ?? "⌃⌥⌘H"
        let keyWorks = !hotkeyFailures.contains { $0.keys == keys }
        say(keyWorks ? tr("카드를 감춥니다. %1 를 누르거나 앱을 한 번 더 열면 다시 보입니다.", keys)
                     : tr("카드를 감춥니다. 단축키가 등록되지 않아, 앱을 한 번 더 열어야 다시 보입니다."))
        hideTimer = Timer.after(2) { AppState.shared.hideNow() }
    }

    private func hideNow() {
        hideTimer = nil
        if visible, !locked { setVisible(false) }
    }

    private func cancelPendingHide() { hideTimer?.invalidate(); hideTimer = nil }

    /// 창을 잃어버렸을 때 되찾는 길: 보이고, 잠금을 풀고, 화면 안으로 데려온다.
    private func showAndUnlock() {
        cancelPendingHide()
        if locked { setLocked(false) }
        if overlay != .none { overlay = .none }
        if !visible { visible = true }
        card?.ensureOnScreen()
        card?.show()
    }

    private func setLocked(_ on: Bool) {
        guard on != locked else { return }
        if on {
            let keys = Hotkeys.rows.first { $0.command == .lock }?.keys ?? "⌃⌥⌘C"
            guard lockHotkeyOK else {
                say(tr("잠금 단축키(%1)를 등록하지 못해 잠그지 않았습니다. 잠그면 풀 길이 없습니다.", keys))
                return
            }
            Preflight.shared.cancelAll()
            ScriptLibrary.closePicker()
            if overlay != .none { overlay = .none }
            locked = true
            card?.setClickThrough(true)
            say(tr("잠갔습니다. 풀 때는 %1 를 누르세요.", keys))
        } else {
            locked = false
            card?.setClickThrough(false)
        }
    }

    // MARK: 대본 읽기

    /// 파일을 읽는다. 못 읽으면 알림을 띄우고 nil.
    private func read(_ url: URL) -> Data? {
        let name = url.lastPathComponent
        guard let data = try? Data(contentsOf: url) else { say(tr("파일을 읽지 못했습니다: %1", name)); return nil }
        guard data.count <= 5_000_000 else { say(tr("파일이 너무 큽니다: %1", name)); return nil }
        return data
    }

    private func load(_ url: URL, remember: Bool) {
        let url = url.standardizedFileURL
        guard let data = read(url) else { return }                    // 못 읽으면 보던 대본을 그대로 둔다
        guard let text = ScriptParser.decode(data) else {             // 글자를 풀지 못해도 보던 대본을 그대로 둔다
            say(tr("파일의 글자를 읽지 못했습니다. UTF-8로 저장해 주세요: %1", url.lastPathComponent))
            return
        }
        let parsed = ScriptParser.parse(text: text, fileName: url.lastPathComponent)
        script = parsed
        scriptURL = url
        lastData = data
        if fileMissing { fileMissing = false }
        if index != 0 { index = 0 }
        startedAt = nil
        finishedElapsed = nil
        setAuto(false)
        stopVoice()
        if overlay != .none { overlay = .none }
        if remember, live { Prefs.set(url.path, .scriptPath) }
        watch(url)
        if let text = Self.warningText(parsed.warnings) { say(text) }
    }

    /// 파일이 바뀌면 다시 읽는다. 지켜보는 쪽은 다른 줄에서 알려 주므로 메인으로 옮겨 받는다.
    private func watch(_ url: URL) {
        watcher?.stop()
        let watcher = ScriptWatcher(url: url) { data in
            DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.fileChanged(url, data) } }
        }
        self.watcher = watcher
        watcher.start()
    }

    private func fileChanged(_ url: URL, _ data: Data?) {
        guard url == scriptURL else { return }                        // 그사이 다른 대본을 열었다
        guard let data else {
            if !fileMissing {
                fileMissing = true
                say(tr("대본 파일이 없어졌습니다. 읽어 둔 대본으로 계속합니다."))
            }
            return
        }
        if fileMissing { fileMissing = false }
        // 내용이 같으면(저장만 다시 했거나 처음 알림) 할 일이 없다. 빈 파일은 저장하는 도중일 수 있어 기다린다.
        guard data != lastData, !data.isEmpty, data.count <= 5_000_000 else { return }
        apply(data, from: url)
    }

    /// 사용자가 시킨 다시 읽기.
    private func reload() {
        guard let url = scriptURL else { say(tr("열어 둔 대본이 없습니다")); return }
        guard let data = read(url) else {
            let gone = !FileManager.default.fileExists(atPath: url.path)
            if fileMissing != gone { fileMissing = gone }
            return
        }
        if fileMissing { fileMissing = false }
        apply(data, from: url)
    }

    /// 새 내용으로 바꾸고, 보던 큐를 새 대본에서 찾아 그 자리에 선다. 시계와 자동 넘김은 그대로 둔다.
    private func apply(_ data: Data, from url: URL) {
        lastData = data
        // 저장하는 도중이거나 글자가 깨진 파일이면 보던 대본을 지운 채 방송하게 되므로, 바꾸지 않고 알리기만 한다.
        guard let text = ScriptParser.decode(data) else {
            say(tr("바뀐 파일의 글자를 읽지 못해 보던 대본을 그대로 씁니다"))
            return
        }
        let old = script
        let new = ScriptParser.parse(text: text, fileName: url.lastPathComponent)
        let wasAtEnd = isAtEnd
        var target = old.cues.isEmpty ? 0 : Playhead.relocate(index, from: old, to: new)
        target = min(max(target, 0), new.cues.count)
        script = new
        if index != target { index = target }
        if new.cues.isEmpty {
            setAuto(false)
            stopVoice()
            if finishedElapsed != nil { finishedElapsed = nil }
        } else if isAtEnd {
            if !wasAtEnd { finishedElapsed = startedAt.map { Date().timeIntervalSince($0) } ?? 0 }
            setAuto(false)
            stopVoice()
        } else {
            if finishedElapsed != nil { finishedElapsed = nil }
            scheduleAuto()
            // 읽던 큐가 그대로면 지금까지 들은 말을 잊지 않는다.
            if old.cues.indices.contains(target), old.cues[target] == new.cues[target], old.cues.count == new.cues.count, old.cues.dropFirst(target + 1).first == new.cues.dropFirst(target + 1).first {} else { voiceCueChanged() }
        }
        // 고치면서 새로 생긴 알림만 말한다. 이미 아는 알림은 '대본' 화면에 늘 적혀 있다.
        say(Self.warningText(new.warnings.filter { !old.warnings.contains($0) }) ?? tr("대본을 다시 읽었습니다"))
    }

    /// 알림이 여럿이면 첫 줄과 개수를 함께 보인다.
    private static func warningText(_ warnings: [String]) -> String? {
        guard let first = warnings.first else { return nil }
        return warnings.count == 1 ? first : tr("%1 (알림 %2개, '대본'에서 볼 수 있습니다)", first, warnings.count)
    }

    // MARK: 알림

    /// 창 안에 3초 동안 보이는 한 줄.
    func say(_ text: String) {
        message = text
        messageTimer?.invalidate()
        messageTimer = Timer.after(3) { AppState.shared.clearMessage() }
    }

    private func clearMessage() {
        messageTimer = nil
        if message != nil { message = nil }
    }

    // MARK: 설정 저장

    private static func clamp(_ value: Double, _ low: Double, _ high: Double, or fallback: Double) -> Double {
        value.isFinite ? min(max(value, low), high) : fallback
    }

    private func save(_ value: Any, _ key: Prefs.Key) {
        if live { Prefs.set(value, key) }
    }

    private func restoreSettings() {
        if let v = Prefs.double(.fontSize) { fontSize = v }
        if let v = Prefs.double(.opacity) { opacity = v }
        if let v = Prefs.int(.charsPerMinute) { charsPerMinute = v }
        if let v = Prefs.int(.previewCount) { previewCount = v }
        language = Prefs.string(.language).flatMap(Lang.init)
    }

    // MARK: 앱 쪽에서 부르는 것 (화면 코드는 쓰지 않는다)

    /// 앱을 켰을 때 한 번. 설정을 되살리고 마지막 대본(없으면 예시)을 연다. 언제나 첫 큐, 잠금 없음, 보임으로 시작한다.
    func bootstrap(card: CardController) {
        self.card = card
        restoreSettings()
        live = true
        let seeded = ScriptLibrary.prepare()
        let forced = ProcessInfo.processInfo.environment["CUECARD_SCRIPT"] ?? ""      // 시험용: 이번 한 번만 이 대본을 연다
        if !forced.isEmpty {
            load(URL(fileURLWithPath: forced), remember: false)
        } else if let path = Prefs.string(.scriptPath), FileManager.default.fileExists(atPath: path) {
            load(URL(fileURLWithPath: path), remember: false)
        } else if let example = seeded ?? ScriptLibrary.example {
            load(example, remember: true)
        }
    }

    /// 앱을 끌 때.
    func shutdown() {
        watcher?.stop(); watcher = nil
        stopVoice()
        autoTimer?.invalidate(); autoTimer = nil
        messageTimer?.invalidate(); messageTimer = nil
        cancelPendingHide()
    }

    func setHotkeys(failures: [HotkeyFailure], lockOK: Bool) {
        if hotkeyFailures != failures { hotkeyFailures = failures }
        lockHotkeyOK = lockOK
    }

    func setShield(_ new: ShieldState) { if shield != new { shield = new } }
    func setStampCurrent(_ on: Bool) { if stampCurrent != on { stampCurrent = on } }
    func setCheckFailed(_ on: Bool) { if checkFailed != on { checkFailed = on } }
    func setCheckMode(_ mode: CheckMode) { if checkMode != mode { checkMode = mode } }
    func setMaxCardHeight(_ height: CGFloat) { if abs(maxCardHeight - height) > 0.5 { maxCardHeight = height } }

    /// 점검 무늬를 보이려고 카드를 화면에 올린다.
    func showForCheck() {
        cancelPendingHide()
        if !visible { visible = true }
        card?.show()
    }

    /// 시험이 읽는 상태 한 줄. 대본 글자는 담지 않는다.
    var debugLine: String {
        let shieldText: String
        switch shield { case .ok: shieldText = "ok"; case .unverified: shieldText = "unverified"; case .breach: shieldText = "breach" }
        let checkText: String
        switch checkMode {
        case .off: checkText = "off"
        case .human: checkText = "human"
        case .tool(_, let exposed): checkText = exposed ? "exposed" : "tool"
        }
        var parts = [
            "index=\(index)", "count=\(script.cues.count)", "locked=\(locked ? 1 : 0)", "visible=\(visible ? 1 : 0)",
            "auto=\(autoOn ? 1 : 0)", "voice=\(voice == .off ? 0 : 1)", "shield=\(shieldText)", "check=\(checkText)", "missing=\(fileMissing ? 1 : 0)",
            "stamp=\(stampCurrent ? 1 : 0)", "font=\(Int(fontSize))", "hotfail=\(hotkeyFailures.count)", "msg=\(message == nil ? 0 : 1)",
        ]
        if let card { parts.append(card.debugSuffix) }
        return "state:" + parts.joined(separator: ":")
    }

    // MARK: 미리보기 (화면을 그림 파일로 찍어 볼 때만 쓴다. 창은 띄우지 않는다)
    func preview(script: Script, index: Int = 0, overlay: Overlay = .none, locked: Bool = false, autoOn: Bool = false,
                 shield: ShieldState = .ok, stampCurrent: Bool = true, checkMode: CheckMode = .off, message: String? = nil,
                 hotkeyFailures: [HotkeyFailure] = [], started: Date? = nil, finishedElapsed: TimeInterval? = nil, fileMissing: Bool = false, checkFailed: Bool = false, voice: VoiceState = .off) {
        self.voice = voice
        self.checkFailed = checkFailed
        self.script = script; self.index = index; self.overlay = overlay; self.locked = locked; self.autoOn = autoOn
        self.shield = shield; self.stampCurrent = stampCurrent; self.checkMode = checkMode; self.message = message
        self.hotkeyFailures = hotkeyFailures; self.startedAt = started; self.finishedElapsed = finishedElapsed; self.fileMissing = fileMissing
    }
}
