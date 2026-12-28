import AppKit
import CueCore
import SwiftUI
import Combine

// 카드 창과 그 크기·자리.
// 너비와 자리는 사용자가 정한다(양옆 가장자리를 끌면 너비, 바탕을 끌면 자리).
// 높이는 언제나 내용에 맞춘다. 이때 위쪽 가장자리는 움직이지 않는다(카메라 바로 아래에 붙어 있어야 하므로).

/// 카드 창. 앱을 앞으로 가져오지 않고, 키보드를 받지 않고, 화면 녹화에 찍히지 않는다.
final class CuePanel: NSPanel {
    /// 점검 도구가 시켜서 일부러 잠깐 녹화에 보이게 한 상태.
    private(set) var isExposed = false

    init(contentRect: NSRect) {
        // .nonactivatingPanel 은 만들 때 넣어야 한다. 나중에 넣으면 먹지 않는다.
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: true)
        super.sharingType = .none                            // 무엇보다 먼저: 화면에 나오기 전에 녹화 숨김
        title = ""                                           // 창 고르는 목록에 대본 이름이 보이지 않게
        isFloatingPanel = true
        level = .statusBar                                   // 보통 창·Dock·메뉴 막대보다 위
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        worksWhenModal = true
        isReleasedWhenClosed = false
        isRestorable = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovableByWindowBackground = true                   // 단추가 아닌 곳을 끌면 창이 움직인다
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
        ignoresMouseEvents = false                           // 한 번은 꼭 정해 둔다. 안 정하면 투명한 곳만 클릭이 지나간다
    }

    /// 누가 무엇을 넣든 녹화 숨김(.none)만 남는다. 드러내는 길은 아래 함수 하나뿐이다.
    override var sharingType: NSWindow.SharingType {
        get { super.sharingType }
        set { isExposed = false; super.sharingType = .none }
    }

    /// 점검의 '노출' 단계만 부른다. 색만 칠한 카드를 몇 초 동안 녹화에 보이게 해서, 점검 도구가 진짜 창을 보고 있는지 확인한다.
    func setExposedForCheck(_ on: Bool) {
        isExposed = on
        if on { super.sharingType = .readOnly } else { super.sharingType = .none }
    }

    override var canBecomeKey: Bool { false }                // 클릭해도 녹화 중인 앱의 키보드를 뺏지 않는다
    override var canBecomeMain: Bool { false }
    /// 메뉴 막대 위에 걸쳐도 그대로 둔다. 한 줄만 내려가도 시선이 카메라에서 멀어진다.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// SwiftUI 가 잰 내용 높이를 창 쪽으로 건네는 상자.
final class HeightBox: @unchecked Sendable {
    private(set) var height: CGFloat = 0
    var onChange: (() -> Void)?
    func report(_ value: CGFloat) {
        guard value.isFinite, value > 0, abs(value - height) > 0.25 else { return }
        height = value
        onChange?()
    }
}

/// 카드 내용을 창 위쪽에 붙여 놓고, 내용이 원하는 높이를 잰다.
/// 창 높이가 아직 안 맞는 순간에도 위쪽 글은 흔들리지 않는다.
private struct TopPinned: Layout {
    let box: HeightBox

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: CardController.defaultWidth, height: 200))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let content = subviews.first else { return }
        // 너비는 창 너비 그대로, 높이는 묻지 않고 내용이 원하는 만큼.
        let wanted = content.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
        content.place(at: CGPoint(x: bounds.minX, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: wanted.height))
        box.report(wanted.height)
    }
}

/// 창에 올리는 뿌리 화면.
struct CardRoot: View {
    let box: HeightBox
    let state: AppState
    var body: some View {
        TopPinned(box: box) { RootView() }.environmentObject(state)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? { (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value }
    /// 모니터를 다시 꽂아도 바뀌지 않는 이름.
    var displayUUID: String? {
        guard let id = displayID, let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }
}

/// 카드 창을 만들고, 높이를 내용에 맞추고, 자리를 기억한다.
@MainActor
final class CardController: NSObject, NSWindowDelegate, NSDraggingDestination {
    nonisolated static let minWidth: CGFloat = 320
    nonisolated static let maxWidth: CGFloat = 720
    nonisolated static let defaultWidth: CGFloat = 440

    /// 지금의 카드 창. 점검에서 한 번 드러낸 창은 버리고 새 창으로 바꾸므로 바뀔 수 있다(replacePanel).
    private(set) var panel: CuePanel
    private let state: AppState
    private let box: HeightBox
    private let host: NSHostingView<CardRoot>
    private var changes: AnyCancellable?
    private var fitObserver: CFRunLoopObserver?
    private var screenWatch: NSObjectProtocol?

    /// 처음 자리를 잡은 뒤에만 자리를 저장한다.
    private var ready = false
    private var fitPending = false
    private var fitting = false
    private var lastWidth: CGFloat = 0
    /// 방금 맞춘 높이들. 두 값 사이를 왔다 갔다 하는 것을 알아채려고 둔다.
    private var recent: [(height: CGFloat, at: CFTimeInterval)] = []
    private var retry: Timer?
    /// 창 높이를 바꾼 횟수. 시험이 읽는다.
    private var fits = 0
    /// 창을 새로 바꿔 끼운 횟수. 시험이 읽는다.
    private var replaced = 0

    var windowNumber: Int { panel.windowNumber }

    init(state: AppState) {
        self.state = state
        let box = HeightBox()
        self.box = box
        let start = NSRect(x: 0, y: 0, width: Self.defaultWidth, height: 200)
        panel = CuePanel(contentRect: start)
        host = NSHostingView(rootView: CardRoot(box: box, state: state))
        super.init()

        host.sizingOptions = []                              // 창 크기는 우리가 정한다. 맡기면 서로 밀고 당긴다
        host.frame = start
        host.autoresizingMask = [.width, .height]
        attach(panel)
        lastWidth = start.width

        // 내용 높이가 바뀌면(화면 쪽에서 알려 준다) 창을 맞춘다.
        box.onChange = { [weak self] in
            if Thread.isMainThread { MainActor.assumeIsolated { self?.heightReported() } }
            else { DispatchQueue.main.async { MainActor.assumeIsolated { self?.heightReported() } } }
        }
        // 상태가 바뀌면 이번 차례가 끝나기 전에 다시 잰다.
        changes = state.objectWillChange.sink { [weak self] _ in
            MainActor.assumeIsolated { self?.changed() }
        }
        // 한 차례(런루프 한 바퀴)에 한 번만 맞춘다. 순서가 중요하다: SwiftUI 가 새 상태로 자리를 잡은 뒤(순서 0),
        // 화면에 내보내기 전(순서 2000000)이어야 내용과 창 크기가 같은 장면에 함께 바뀐다. 그래서 그 사이인 1000000 이다.
        let moments = CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue
        let observer = CFRunLoopObserverCreateWithHandler(kCFAllocatorDefault, moments, true, 1_000_000) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.flushFit() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        fitObserver = observer
        screenWatch = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
    }

    // MARK: 창 바꿔 끼우기

    /// 창에 내용과 받는 일을 건다. 처음 만들 때와 창을 바꿔 끼울 때 쓴다.
    private func attach(_ panel: CuePanel) {
        panel.contentView = host
        panel.delegate = self
        panel.contentMinSize = NSSize(width: Self.minWidth, height: 40)
        panel.contentMaxSize = NSSize(width: Self.maxWidth, height: 10000)
        panel.registerForDraggedTypes([.fileURL])
    }

    /// 카드 창을 새로 만들어 바꿔 끼운다. 자리, 크기, 내용, 클릭 통과는 그대로다.
    /// 한 번이라도 녹화에 보이게 했던 창은 다시 쓰지 않는다. 이 맥(macOS 27.3)에서 확인한 것:
    /// Finder 로 켠 앱에서는 보이게 했다가 다시 숨긴 창을 창 서버가 계속 '보임'(값 1)이라고 알려 준다.
    /// 실제 캡처에서는 빠지지만, 그러면 지킴이가 믿을 값이 없어 대본을 가린 채로 남는다.
    /// 새로 태어난 창은 처음부터 숨김이고 창 서버 값도 0 이다.
    func replacePanel() {
        let old = panel
        let frame = old.frame
        let wasVisible = old.isVisible
        let fresh = CuePanel(contentRect: frame)             // 태어날 때부터 녹화 숨김
        fresh.setFrame(frame, display: false)
        fresh.ignoresMouseEvents = old.ignoresMouseEvents
        old.delegate = nil
        old.unregisterDraggedTypes()
        old.contentView = NSView(frame: .zero)               // 내용을 새 창으로 옮기기 전에 옛 창에서 뗀다
        panel = fresh
        host.frame = NSRect(origin: .zero, size: frame.size)
        attach(fresh)
        replaced += 1
        if wasVisible {
            show()
            fresh.displayIfNeeded()
        }
        old.setExposedForCheck(false)
        old.orderOut(nil)
        old.close()
        requestFit()
    }

    // MARK: 보이기

    /// 앱을 켰을 때: 기억한 자리(없으면 카메라 아래)에 놓고, 높이를 맞춘 다음 보인다.
    func showFirst() {
        let height = panel.frame.height
        panel.setFrame(restoredFrame(height: height) ?? defaultFrame(width: Self.defaultWidth, height: height), display: false)
        lastWidth = panel.frame.width
        refreshMaxHeight()
        measure()
        applyFit()
        ready = true
        show()
        requestFit()
    }

    /// 녹화 숨김이 확인된 창만 화면에 올린다. 앱을 앞으로 가져오지 않는다.
    func show() {
        guard CaptureShield.installed, panel.sharingType == .none else { return }
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }

    /// 방송 잠금: 클릭이 창을 지나 아래 앱으로 간다.
    func setClickThrough(_ on: Bool) { panel.ignoresMouseEvents = on }

    // MARK: 높이 맞추기

    /// 다음 그리기 직전에 높이를 다시 맞춘다. 여러 번 불러도 한 번만 한다.
    func requestFit() {
        fitPending = true
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }

    /// 지금 바로 재고 맞추고 그린다. 점검 무늬처럼 '그려진 뒤'가 중요한 때 쓴다.
    func fitNow() {
        fitPending = true
        flushFit()
        panel.displayIfNeeded()
    }

    /// 상태나 너비가 바뀌었다(높이가 달라질 까닭이 생겼다).
    private func changed() {
        recent.removeAll()
        requestFit()
    }

    private func heightReported() { requestFit() }

    private func flushFit() {
        guard fitPending, !fitting else { return }
        fitPending = false
        fitting = true
        measure()                                            // 너비가 바뀐 직후처럼 아직 재지 않았으면 지금 잰다
        fitting = false
        fitPending = false                                   // 방금 잰 값으로 바로 맞추니 한 번 더 돌 것이 없다
        applyFit()
    }

    /// SwiftUI 가 새 상태로 자리를 잡게 한다. 그러면 TopPinned 가 내용 높이를 상자에 적는다.
    private func measure() {
        host.needsLayout = true
        host.layoutSubtreeIfNeeded()
    }

    /// 창 높이를 내용 높이로. 위쪽 가장자리는 그대로 둔다.
    private func applyFit() {
        let natural = box.height
        guard natural > 1 else { return }
        let height = min(max(natural.rounded(.up), 40), state.maxCardHeight)
        let frame = panel.frame
        guard abs(frame.height - height) >= 0.5 else { return }
        if bouncing(to: height) { return }
        fits += 1
        panel.setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height), display: true)
    }

    /// 까닭 없이 두 높이 사이를 오가면(A, B, A, B …) 큰 쪽에 멈춘다. 화면 쪽 실수로 창이 떨리는 일을 막는 안전장치다.
    private func bouncing(to height: CGFloat) -> Bool {
        let now = CACurrentMediaTime()
        recent.removeAll { now - $0.at > 0.5 }
        let n = recent.count
        if n >= 3, recent[n - 2].height == height, recent[n - 1].height == recent[n - 3].height, recent[n - 1].height > height {
            retry?.invalidate()
            retry = Timer.after(0.6) { [weak self] in self?.changed() }
            return true
        }
        recent.append((height, now))
        if recent.count > 8 { recent.removeFirst() }
        return false
    }

    // MARK: 자리

    /// 녹화하는 메인 모니터.
    private func mainScreen() -> NSScreen? {
        let id = CGMainDisplayID()
        return NSScreen.screens.first { $0.displayID == id } ?? NSScreen.screens.first
    }

    /// 처음 자리: 메인 모니터 위쪽 가운데, 화면 맨 위에 딱 붙인다(카메라 바로 아래).
    private func defaultFrame(width: CGFloat, height: CGFloat) -> NSRect {
        let screen = mainScreen()?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSRect(x: (screen.midX - width / 2).rounded(), y: screen.maxY - height, width: width, height: height)
    }

    /// 창이 가장 많이 걸친 모니터.
    private func screen(for frame: NSRect) -> NSScreen? {
        var best: (screen: NSScreen, area: CGFloat)?
        for screen in NSScreen.screens {
            let part = screen.frame.intersection(frame)
            let area = part.isNull ? 0 : part.width * part.height
            if area > 0, area > (best?.area ?? 0) { best = (screen, area) }
        }
        return best?.screen
    }

    /// 창 윗부분(끌어서 옮길 수 있는 곳)이 어느 모니터에든 넉넉히 보이는가.
    private func reachable(_ frame: NSRect) -> Bool {
        let head = NSRect(x: frame.minX, y: frame.maxY - min(60, frame.height), width: frame.width, height: min(60, frame.height))
        return NSScreen.screens.contains { screen in
            let part = screen.frame.intersection(head)
            return !part.isNull && part.width >= 120 && part.height >= 30
        }
    }

    private func restoredFrame(height: CGFloat) -> NSRect? {
        guard let uuid = Prefs.string(.panelDisplay), let x = Prefs.double(.panelX), let top = Prefs.double(.panelTop), let width = Prefs.double(.panelWidth),
              x.isFinite, top.isFinite, width.isFinite,
              let screen = NSScreen.screens.first(where: { $0.displayUUID == uuid }) else { return nil }
        let w = min(max(CGFloat(width), Self.minWidth), Self.maxWidth)
        let frame = NSRect(x: screen.frame.minX + CGFloat(x), y: screen.frame.maxY - CGFloat(top) - height, width: w, height: height)
        return reachable(frame) ? frame : nil
    }

    /// 지금 자리를 모니터 이름과 함께 적어 둔다.
    func savePosition() {
        guard ready else { return }
        let frame = panel.frame
        guard let screen = screen(for: frame), let uuid = screen.displayUUID else { return }
        Prefs.set(uuid, .panelDisplay)
        Prefs.set(Double(frame.minX - screen.frame.minX), .panelX)
        Prefs.set(Double(screen.frame.maxY - frame.maxY), .panelTop)
        Prefs.set(Double(frame.width), .panelWidth)
    }

    /// 창을 메인 화면 위쪽 가운데로 되돌린다. 너비도 처음 값으로.
    func resetPosition() {
        panel.setFrame(defaultFrame(width: Self.defaultWidth, height: panel.frame.height), display: true)
        moved()
    }

    /// 창이 화면 밖에 있으면 데려온다. 모니터를 뽑았거나 배치를 바꿨을 때, 그리고 '보이기' 명령에서 부른다.
    func ensureOnScreen() {
        var frame = panel.frame
        guard reachable(frame), let screen = screen(for: frame)?.frame else { resetPosition(); return }
        frame.origin.x = min(max(frame.minX, screen.minX), max(screen.minX, screen.maxX - frame.width))
        let top = max(min(frame.maxY, screen.maxY), min(screen.maxY, screen.minY + frame.height))
        frame.origin.y = top - frame.height
        if frame != panel.frame { panel.setFrame(frame, display: true) }
        moved()
    }

    private func moved() {
        if abs(panel.frame.width - lastWidth) > 0.5 { lastWidth = panel.frame.width }
        refreshMaxHeight()
        changed()
        savePosition()
    }

    private func screensChanged() {
        guard ready else { return }
        ensureOnScreen()
    }

    /// 카드가 가질 수 있는 가장 큰 높이: 화면 높이의 70%, 많아도 900.
    private func refreshMaxHeight() {
        let screen = screen(for: panel.frame) ?? mainScreen()
        let height = ((screen?.frame.height ?? 900) * 0.7).rounded(.down)
        state.setMaxCardHeight(min(height, 900))
    }

    // MARK: 창이 알려 주는 일

    /// 손으로는 너비만 바꿀 수 있다. 높이는 언제나 내용에 맞춘 값 그대로 돌려준다.
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        NSSize(width: min(max(frameSize.width, Self.minWidth), Self.maxWidth), height: sender.frame.height)
    }

    func windowDidResize(_ notification: Notification) {
        // 우리가 높이를 맞춘 것이면 넘어간다. 너비가 바뀌었을 때만 줄바꿈이 달라져 다시 재야 한다.
        guard abs(panel.frame.width - lastWidth) > 0.5 else { return }
        lastWidth = panel.frame.width
        changed()
    }

    func windowDidEndLiveResize(_ notification: Notification) { savePosition() }

    func windowDidMove(_ notification: Notification) {
        refreshMaxHeight()
        savePosition()
    }

    func windowDidChangeScreen(_ notification: Notification) { refreshMaxHeight() }

    // MARK: 파일 끌어다 놓기

    private func droppedScript(_ info: NSDraggingInfo) -> URL? {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.first { ScriptLibrary.isScript($0) }
    }

    func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !state.locked else { return [] }
        if droppedScript(sender) != nil { return .copy }
        if sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) {
            state.say(tr("txt, md 파일만 열 수 있습니다"))
        }
        return []
    }

    func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard !state.locked, let url = droppedScript(sender) else { return false }
        state.open(url)
        return true
    }

    // MARK: 시험용

    /// 창 자리, 높이 맞춤 횟수, 클릭을 받는지(click 1/0), 녹화 숨김 값(sharing 0 이 숨김), 창 번호, 창을 바꿔 끼운 횟수. 시험이 읽는다.
    var debugSuffix: String {
        let f = panel.frame
        return String(format: "frame=%.0f,%.0f,%.0f,%.0f:fits=%d:max=%.0f:click=%d:sharing=%d:window=%d:replaced=%d", f.minX, f.minY, f.width, f.height, fits, state.maxCardHeight,
                      panel.ignoresMouseEvents ? 0 : 1, Int(panel.sharingType.rawValue), panel.windowNumber, replaced)
    }
}
