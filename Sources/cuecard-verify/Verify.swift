import AppKit
import CoreImage
import CoreMedia
import ScreenCaptureKit

// MARK: 시작점

/// 큐카드 창이 화면 캡처에 안 잡히는지 재는 도구. 화면 기록 권한이 있는 터미널에서 실행한다.
@main enum Verify {
    @MainActor static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let options: Options
        switch Options.parse(Array(CommandLine.arguments.dropFirst())) {
        case .run(let o):
            options = o
        case .help:
            print(Options.usage)
            exit(0)
        case .bad(let why):
            FileHandle.standardError.write(Data((why + "\n\n" + Options.usage + "\n").utf8))
            exit(64)
        }
        // 비교용 초록 띠를 띄우려면 앱 객체가 있어야 한다. Dock 에 안 나오는 보조 앱으로 둔다.
        NSApplication.shared.setActivationPolicy(.accessory)
        let runner = Runner(options)
        Task { @MainActor in await runner.run() }
        // app.run() 을 쓰면 한 번 앞으로 나와 터미널의 글쇠 입력을 뺏는다. 그래서 런루프만 돌린다.
        CFRunLoopRun()
    }
}

// MARK: 옵션

/// 실행할 때 받는 옵션.
struct Options {
    var deep = true
    var obs = true
    var hold = 0
    var interactive = false
    var json = false
    /// 알림 이름의 앞부분. 시험할 때만 바꾼다 (숨은 옵션 --bus).
    var bus = "local.cuecard"
    /// OBS 로 볼 앱의 번들 아이디. 시험할 때만 바꾼다 (숨은 옵션 --obs-id).
    var obsID = "com.obsproject.obs-studio"

    static let usage = """
    쓰는 법: cuecard-verify [옵션]
      큐카드를 켜 둔 채로 실행하면, 큐카드 창이 화면 캡처(OBS 녹화)에 잡히는지 잽니다.
      몇 초 동안 큐카드는 분홍으로, 그 아래 비교용 띠는 초록으로 바뀝니다.

      --hold N        잰 뒤에도 무늬를 N초 더 띄워 둡니다 (OBS 미리보기를 직접 볼 때, 최대 20)
      --interactive   분홍 카드가 눈에 보였는지 묻습니다
      --no-deep       큐카드 창을 일부러 잠깐 보이게 하는 확인을 건너뜁니다
      --no-obs        OBS 미리보기 확인을 건너뜁니다
      --json          마지막 줄에 결과를 JSON 한 줄로 더 적습니다
      --help          이 도움말

    끝날 때 값: 0 통과, 1 실패(녹화에 보임), 2 판정 불가
    """

    enum Parsed {
        case run(Options)
        case help
        case bad(String)
    }

    static func parse(_ args: [String]) -> Parsed {
        var o = Options()
        var i = 0
        while i < args.count {
            let a = args[i]
            switch a {
            case "--no-deep": o.deep = false
            case "--no-obs": o.obs = false
            case "--interactive": o.interactive = true
            case "--json": o.json = true
            case "--help", "-h": return .help
            case "--hold":
                guard i + 1 < args.count, let n = Int(args[i + 1]), n >= 0 else { return .bad("--hold 뒤에는 초를 숫자로 적어 주세요.") }
                o.hold = min(n, 20)
                i += 1
            case "--bus":
                guard i + 1 < args.count, !args[i + 1].isEmpty else { return .bad("--bus 뒤에는 이름을 적어 주세요.") }
                o.bus = args[i + 1]
                i += 1
            case "--obs-id":
                guard i + 1 < args.count, !args[i + 1].isEmpty else { return .bad("--obs-id 뒤에는 번들 아이디를 적어 주세요.") }
                o.obsID = args[i + 1]
                i += 1
            default:
                return .bad("모르는 옵션입니다: \(a)")
            }
            i += 1
        }
        return .run(o)
    }
}

/// 점검의 결론.
enum Verdict: String {
    case pass, leak, invalid

    var code: Int32 {
        switch self {
        case .pass: return 0
        case .leak: return 1
        case .invalid: return 2
        }
    }

    var label: String {
        switch self {
        case .pass: return "통과"
        case .leak: return "실패(보임)"
        case .invalid: return "판정 불가"
        }
    }
}

// MARK: 알림 버스

/// 큐카드 앱과 말을 주고받는 통로 (분산 알림). 보낼 때는 <앞부분>.verify, 답은 <앞부분>.reply 로 온다.
@MainActor final class Bus: NSObject {
    private let verifyName: Notification.Name
    private let replyName: Notification.Name
    private var inbox: [String] = []
    private var waiters: [Int: (accept: (String) -> Bool, done: (String?) -> Void)] = [:]
    private var nextID = 0

    init(prefix: String) {
        verifyName = Notification.Name(prefix + ".verify")
        replyName = Notification.Name(prefix + ".reply")
        super.init()
        // 이 도구는 앞에 나와 있지 않으므로, 밀리지 않고 바로 받도록 한다.
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(got(_:)), name: replyName, object: nil, suspensionBehavior: .deliverImmediately)
    }

    /// 답의 첫 낱말 (첫 ":" 앞).
    static func head(_ s: String) -> String {
        String(s.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
    }

    /// 답에서 첫 ":" 뒤의 나머지.
    static func tail(_ s: String) -> String {
        let parts = s.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        return parts.count > 1 ? String(parts[1]) : ""
    }

    @objc private func got(_ note: Notification) {
        guard let s = note.object as? String else { return }
        for (id, w) in waiters where w.accept(s) {
            waiters[id] = nil
            w.done(s)
            return
        }
        inbox.append(s)
        if inbox.count > 50 { inbox.removeFirst() }
    }

    func send(_ message: String) {
        DistributedNotificationCenter.default().postNotificationName(verifyName, object: message, userInfo: nil, deliverImmediately: true)
    }

    /// 주 스레드가 아닌 곳(시간 초과 감시)에서 급히 보낼 때 쓴다.
    nonisolated static func sendRaw(prefix: String, _ message: String) {
        DistributedNotificationCenter.default().postNotificationName(Notification.Name(prefix + ".verify"), object: message, userInfo: nil, deliverImmediately: true)
    }

    /// 첫 낱말이 heads 중 하나인 답을 기다린다. 이미 와 있으면 바로 돌려준다. 시간이 지나면 nil.
    func wait(_ seconds: Double, heads: [String]) async -> String? {
        let accept: (String) -> Bool = { heads.contains(Bus.head($0)) }
        if let i = inbox.firstIndex(where: accept) { return inbox.remove(at: i) }
        let id = nextID
        nextID += 1
        return await withCheckedContinuation { (c: CheckedContinuation<String?, Never>) in
            waiters[id] = (accept, { c.resume(returning: $0) })
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                guard let self, let w = self.waiters[id] else { return }
                self.waiters[id] = nil
                w.done(nil)
            }
        }
    }

    /// 말을 보내고 답을 기다린다. 같은 종류의 옛 답은 먼저 버린다.
    func ask(_ message: String, _ seconds: Double, heads: [String]) async -> String? {
        inbox.removeAll { heads.contains(Bus.head($0)) }
        send(message)
        return await wait(seconds, heads: heads)
    }
}

// MARK: 창과 화면

/// 창 서버가 알려 주는 창 하나의 상태. 좌표는 점 단위, 메인 화면의 왼쪽 위가 (0, 0).
struct WindowInfo {
    var bounds: CGRect
    var layer: Int
    var alpha: Double
    var onScreen: Bool
    /// kCGWindowSharingState. 0 이면 캡처에서 빠지는 창. 못 읽으면 nil.
    var sharing: Int?
    var pid: Int32

    /// 창 번호로 바로 묻는다. 화면에서 내려간(숨긴) 창도 읽힌다.
    static func read(_ id: CGWindowID) -> WindowInfo? {
        guard id != 0 else { return nil }
        // 이 함수는 창 번호를 숫자 객체가 아니라 값 그대로 담은 배열을 받는다.
        var value = UnsafeRawPointer(bitPattern: UInt(id))
        guard let ids = CFArrayCreate(kCFAllocatorDefault, &value, 1, nil),
              let list = CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]],
              let d = list.first(where: { ($0[kCGWindowNumber as String] as? Int) == Int(id) }),
              let bd = d[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: bd as CFDictionary) else { return nil }
        return WindowInfo(
            bounds: bounds,
            layer: d[kCGWindowLayer as String] as? Int ?? 0,
            alpha: d[kCGWindowAlpha as String] as? Double ?? 1,
            onScreen: d[kCGWindowIsOnscreen as String] as? Bool ?? false,
            sharing: d[kCGWindowSharingState as String] as? Int,
            pid: Int32(d[kCGWindowOwnerPID as String] as? Int ?? 0)
        )
    }
}

/// 모니터 고르기와 좌표 바꾸기.
enum Geometry {
    /// 네모가 가장 많이 걸쳐 있는 모니터.
    static func display(for rect: CGRect) -> (id: CGDirectDisplayID, bounds: CGRect)? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &n) == .success else { return nil }
        var best: (id: CGDirectDisplayID, bounds: CGRect)?
        var bestArea: CGFloat = 0
        for id in ids.prefix(Int(n)) {
            let b = CGDisplayBounds(id)
            let part = b.intersection(rect)
            let area = part.isNull ? 0 : part.width * part.height
            if area > bestArea {
                bestArea = area
                best = (id, b)
            }
        }
        return best
    }

    /// 모니터 이름.
    @MainActor static func displayName(_ id: CGDirectDisplayID) -> String {
        let screen = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }
        let name = screen?.localizedName ?? "모니터"
        return id == CGMainDisplayID() ? name + " (메인)" : name
    }

    /// 비교 띠가 큐카드 창을 덮으면, 큐카드 창에서 덮이지 않은 쪽(위나 아래 중 큰 쪽)만 남긴다.
    static func remainder(of app: CGRect, minus control: CGRect) -> CGRect {
        let overlap = app.intersection(control)
        if overlap.isNull || overlap.isEmpty { return app }
        let above = CGRect(x: app.minX, y: app.minY, width: app.width, height: max(0, control.minY - app.minY))
        let below = CGRect(x: app.minX, y: control.maxY, width: app.width, height: max(0, app.maxY - control.maxY))
        return above.height >= below.height ? above : below
    }

    /// 화면 좌표의 네모를 캡처 그림의 픽셀 네모로 바꾼다. 둥근 모서리와 테두리를 피하려고 조금 안쪽만 본다.
    static func imageRect(_ rect: CGRect, display: CGRect, width: Int, height: Int) -> CGRect {
        guard rect.width > 0, rect.height > 0, display.width > 0, display.height > 0 else { return .zero }
        let inner = rect.insetBy(dx: min(8, rect.width * 0.1), dy: min(8, rect.height * 0.1)).intersection(display)
        if inner.isNull || inner.isEmpty { return .zero }
        let sx = CGFloat(width) / display.width
        let sy = CGFloat(height) / display.height
        return CGRect(x: (inner.minX - display.minX) * sx, y: (inner.minY - display.minY) * sy, width: inner.width * sx, height: inner.height * sy)
    }
}

// MARK: 픽셀 세기

/// 센 결과: 본 픽셀 수와, 그중 초록·분홍에 가까운 픽셀 수.
struct PixelCount {
    var total = 0
    var green = 0
    var magenta = 0
}

/// 캡처한 그림의 픽셀 (RGBA 8비트, sRGB, 첫 줄이 맨 위).
struct Bitmap {
    let width: Int
    let height: Int
    private let data: [UInt8]

    init?(_ image: CGImage) {
        let w = image.width
        let h = image.height
        guard w > 0, h > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let ok = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        width = w
        height = h
        data = bytes
    }

    /// 네모(픽셀, 왼쪽 위 기준) 안에서 순수한 초록(#00FF00)·분홍(#FF00FF)에 가까운 픽셀을 센다.
    /// rect 가 nil 이면 그림 전체. tol 은 색 성분마다 봐주는 차이.
    func count(in rect: CGRect?, tol: Int) -> PixelCount {
        var x0 = 0, y0 = 0, x1 = width, y1 = height
        if let r = rect {
            guard !r.isNull, !r.isInfinite, r.width >= 1, r.height >= 1 else { return PixelCount() }
            x0 = max(0, Int(r.minX.rounded(.up)))
            x1 = min(width, Int(r.maxX.rounded(.down)))
            y0 = max(0, Int(r.minY.rounded(.up)))
            y1 = min(height, Int(r.maxY.rounded(.down)))
        }
        guard x1 > x0, y1 > y0 else { return PixelCount() }
        let low = UInt8(max(0, min(127, tol)))
        let high = UInt8(255 - Int(low))
        var green = 0
        var magenta = 0
        data.withUnsafeBufferPointer { p in
            for y in y0..<y1 {
                var i = (y * width + x0) * 4
                for _ in x0..<x1 {
                    let r = p[i], g = p[i + 1], b = p[i + 2]
                    if g >= high {
                        if r <= low && b <= low { green += 1 }
                    } else if g <= low {
                        if r >= high && b >= high { magenta += 1 }
                    }
                    i += 4
                }
            }
        }
        return PixelCount(total: (x1 - x0) * (y1 - y0), green: green, magenta: magenta)
    }
}

// MARK: 캡처

/// 연속 캡처에서 가장 최근 장면을 붙잡아 둔다.
final class FrameGrabber: NSObject, SCStreamOutput, @unchecked Sendable {
    private let lock = NSLock()
    private var last: CGImage?
    private let context = CIContext()

    var image: CGImage? {
        lock.lock()
        defer { lock.unlock() }
        return last
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, buffer.isValid, let pixels = buffer.imageBuffer else { return }
        let ci = CIImage(cvPixelBuffer: pixels)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let cg = context.createCGImage(ci, from: ci.extent, format: .RGBA8, colorSpace: space) else { return }
        lock.lock()
        last = cg
        lock.unlock()
    }
}

/// 화면을 OBS 와 같은 방식(ScreenCaptureKit)으로 찍는다.
enum Capture {
    /// 점 단위 크기, sRGB 로 찍는 설정.
    static func config(width: Int, height: Int) -> SCStreamConfiguration {
        let c = SCStreamConfiguration()
        c.width = max(2, width)
        c.height = max(2, height)
        c.pixelFormat = kCVPixelFormatType_32BGRA
        c.colorSpaceName = CGColorSpace.sRGB
        c.showsCursor = false
        c.queueDepth = 5
        c.minimumFrameInterval = CMTime(value: 1, timescale: 10)
        return c
    }

    /// 연속 캡처(SCStream)를 켜고 seconds 초쯤 뒤의 장면을 돌려준다.
    static func streamFrame(_ filter: SCContentFilter, _ config: SCStreamConfiguration, seconds: Double) async throws -> CGImage? {
        let grabber = FrameGrabber()
        let stream = SCStream(filter: filter, configuration: config, delegate: nil)
        try stream.addStreamOutput(grabber, type: .screen, sampleHandlerQueue: DispatchQueue(label: "cuecard.verify.frames"))
        try await stream.startCapture()
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        // 화면이 멈춰 있으면 첫 장면이 늦게 올 수 있어 조금 더 기다려 본다.
        var extra = 0
        while grabber.image == nil && extra < 10 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            extra += 1
        }
        try? await stream.stopCapture()
        return grabber.image
    }

    /// 한 장 캡처(SCScreenshotManager).
    static func screenshot(_ filter: SCContentFilter, _ config: SCStreamConfiguration) async throws -> CGImage {
        try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}

/// 캡처 한 번에서 잰 값.
struct Sample {
    /// 초록 띠 자리에서 초록으로 찍힌 비율 (0...1). 캡처가 제대로 됐는지 보는 기준.
    var control: Double
    /// 큐카드 창 자리에서 분홍으로 찍힌 비율 (0...1). 숨김이 되면 0 이어야 한다.
    var app: Double
    var greenAll: Int
    var magentaAll: Int

    var json: [String: Any] { ["control": control, "app": app, "greenAll": greenAll, "magentaAll": magentaAll] }
}

// MARK: 점검 흐름

/// 점검 한 번의 흐름: 찾기 → 무늬 → 캡처 → 노출 확인 → OBS 미리보기 → 결론.
@MainActor final class Runner {
    private enum Shot { case stream, still }
    private enum Deep { case off, done, skipped(String) }
    private enum ObsResult { case off, absent, unknown, hidden, leak }

    private let opt: Options
    private let bus: Bus
    private var signalSources: [DispatchSourceSignal] = []
    private var summary: [String: Any] = [:]

    private var control: NSPanel?
    private var patternSent = false
    private var patternStart = Date()

    private var appID: CGWindowID = 0
    private var controlID: CGWindowID = 0
    private var displayBounds = CGRect.zero
    private var filter: SCContentFilter?
    private var config: SCStreamConfiguration?
    private var problem = ""
    private var obsTargets: [(window: SCWindow, base: PixelCount)] = []

    init(_ options: Options) {
        opt = options
        bus = Bus(prefix: options.bus)
    }

    // MARK: 작은 도구

    private var lastLineEmpty = true

    /// 한 줄 적는다. 빈 줄이 연달아 나오지 않게 한다.
    private func say(_ text: String) {
        if text.isEmpty && lastLineEmpty { return }
        lastLineEmpty = text.isEmpty
        print(text)
    }

    private func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private func percent(_ v: Double, digits: Int = 1) -> String {
        String(format: "%.\(digits)f%%", v * 100)
    }

    private func number(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = ","
        f.usesGroupingSeparator = true
        return f.string(from: NSNumber(value: n)) ?? String(n)
    }

    // MARK: 중단과 시간 초과

    /// Ctrl-C 나 창 닫기로 끊겨도 무늬와 초록 띠를 치운다.
    private func installSignals() {
        for sig in [SIGINT, SIGTERM, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.interrupted() }
            }
            source.resume()
            signalSources.append(source)
        }
    }

    private func interrupted() {
        if patternSent { bus.send("pattern-off") }
        control?.orderOut(nil)
        print("\n중단했습니다. 점검 무늬를 껐습니다.")
        usleep(300_000) // 알림이 나갈 틈
        exit(130)
    }

    /// 캡처가 멈춰 버려도 이 도구가 끝없이 남지 않게 한다.
    private func startWatchdog() {
        let limit = 45.0 + Double(opt.hold) + (opt.interactive ? 20.0 : 0.0)
        let prefix = opt.bus
        let json = opt.json
        DispatchQueue.global().asyncAfter(deadline: .now() + limit) {
            Bus.sendRaw(prefix: prefix, "pattern-off")
            print("\n판정 불가: 시간이 너무 오래 걸려 그만둡니다.")
            if json { print(#"{"exit":2,"message":"시간 초과","verdict":"invalid"}"#) }
            usleep(300_000)
            exit(2)
        }
    }

    // MARK: 끝내기

    private func cleanup() async {
        control?.orderOut(nil)
        control = nil
        if patternSent {
            patternSent = false
            if await bus.ask("pattern-off", 0.8, heads: ["pattern-off"]) == nil {
                say("   (큐카드가 무늬 끄기에 답하지 않았습니다. 무늬는 조금 뒤 저절로 꺼집니다.)")
            }
        }
    }

    /// 치우고, 결론을 적고, 끝낸다. 통과일 때만 큐카드에 통과 기록을 남긴다.
    private func finish(_ verdict: Verdict, _ message: String, _ more: [String] = []) async -> Never {
        await cleanup()
        say("")
        say("\(verdict.label): \(message)")
        for line in more { say("  " + line) }
        var stamped = false
        if verdict == .pass {
            stamped = await bus.ask("stamp", 1.5, heads: ["stamped"]) != nil
            say(stamped ? "  큐카드에 통과 기록을 남겼습니다." : "  큐카드가 통과 기록 요청에 답하지 않았습니다.")
        }
        if opt.json {
            summary["verdict"] = verdict.rawValue
            summary["exit"] = Int(verdict.code)
            summary["message"] = message
            summary["stamp"] = stamped
            say(JSONLine.text(summary))
        }
        exit(verdict.code)
    }

    // MARK: 재기

    /// 비교용 초록 띠를 큐카드 창 바로 아래에 띄운다. 자리가 없으면 위에, 그래도 없으면 화면 안으로 밀어 넣는다.
    private func showControl(app: CGRect, display: CGRect) {
        let height: CGFloat = 60
        let width = min(app.width, display.width)
        let x = min(max(app.minX, display.minX), display.maxX - width)
        var y = app.maxY
        if y + height > display.maxY {
            y = app.minY - height >= display.minY ? app.minY - height : display.maxY - height
        }
        // AppKit 좌표는 메인 화면의 왼쪽 아래가 (0, 0) 이다.
        let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
        let frame = NSRect(x: x, y: mainHeight - y - height, width: width, height: height)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.sharingType = .readOnly // 일부러 캡처에 보이게 둔다. 이 띠가 찍혀야 캡처가 제대로 된 것이다.
        panel.backgroundColor = NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)
        panel.isOpaque = true
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        control = panel
        controlID = CGWindowID(panel.windowNumber)
    }

    private func grab(_ shot: Shot) async -> Bitmap? {
        guard let filter, let config else { return nil }
        do {
            let image: CGImage?
            switch shot {
            case .stream: image = try await Capture.streamFrame(filter, config, seconds: 1.0)
            case .still: image = try await Capture.screenshot(filter, config)
            }
            guard let image, let bitmap = Bitmap(image) else {
                problem = "캡처한 그림이 비어 있습니다."
                return nil
            }
            return bitmap
        } catch {
            problem = "화면을 캡처하지 못했습니다 (\(error.localizedDescription))."
            return nil
        }
    }

    /// 화면을 한 번 찍어 초록 띠와 큐카드 자리의 색을 잰다. 찍는 사이에 창이 움직였으면 다시 찍는다.
    private func measure(_ shot: Shot) async -> Sample? {
        for _ in 0..<3 {
            guard let a0 = WindowInfo.read(appID), let c0 = WindowInfo.read(controlID) else {
                problem = "점검하는 동안 창이 사라졌습니다."
                return nil
            }
            guard let bitmap = await grab(shot) else { return nil }
            guard let a1 = WindowInfo.read(appID), let c1 = WindowInfo.read(controlID) else {
                problem = "점검하는 동안 창이 사라졌습니다."
                return nil
            }
            if a0.bounds != a1.bounds || c0.bounds != c1.bounds {
                problem = "점검하는 동안 창이 계속 움직였습니다."
                await pause(0.3)
                continue
            }
            let appRect = Geometry.remainder(of: a1.bounds, minus: c1.bounds)
            let appCount = bitmap.count(in: Geometry.imageRect(appRect, display: displayBounds, width: bitmap.width, height: bitmap.height), tol: 60)
            let controlCount = bitmap.count(in: Geometry.imageRect(c1.bounds, display: displayBounds, width: bitmap.width, height: bitmap.height), tol: 60)
            guard appCount.total >= 400, controlCount.total >= 400 else {
                problem = "잴 자리가 너무 좁습니다. 큐카드 창을 화면 안쪽으로 옮기고 다시 해 주세요."
                return nil
            }
            let all = bitmap.count(in: nil, tol: 60)
            return Sample(control: Double(controlCount.green) / Double(controlCount.total),
                          app: Double(appCount.magenta) / Double(appCount.total),
                          greenAll: all.green, magentaAll: all.magenta)
        }
        return nil
    }

    // MARK: OBS 미리보기

    private func obsWindows(_ content: SCShareableContent) -> [SCWindow] {
        let found = content.windows.filter {
            $0.owningApplication?.bundleIdentifier == opt.obsID && $0.isOnScreen && $0.windowLayer == 0
                && $0.frame.width > 400 && $0.frame.height > 300
        }
        return Array(found.sorted { $0.frame.width * $0.frame.height > $1.frame.width * $1.frame.height }.prefix(3))
    }

    /// OBS 창 하나를 2배 크기로 찍어 초록·분홍 픽셀을 센다.
    private func obsCount(_ window: SCWindow) async -> PixelCount? {
        let config = SCStreamConfiguration()
        config.width = max(2, Int(window.frame.width * 2))
        config.height = max(2, Int(window.frame.height * 2))
        config.colorSpaceName = CGColorSpace.sRGB
        config.showsCursor = false
        let filter = SCContentFilter(desktopIndependentWindow: window)
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config),
              let bitmap = Bitmap(image) else { return nil }
        return bitmap.count(in: nil, tol: 40)
    }

    /// 무늬가 떠 있는 동안 OBS 창을 찍어, 무늬 때문에 늘어난 초록·분홍 픽셀로 판단한다.
    private func obsStep() async -> (result: ObsResult, green: Int, magenta: Int) {
        var outcome: (result: ObsResult, green: Int, magenta: Int) = (.unknown, 0, 0)
        for attempt in 0..<2 {
            var best: (green: Int, magenta: Int) = (0, 0)
            var leak: (green: Int, magenta: Int)?
            for target in obsTargets {
                guard let now = await obsCount(target.window) else { continue }
                let green = max(0, now.green - target.base.green)
                let magenta = max(0, now.magenta - target.base.magenta)
                if green > best.green { best = (green, magenta) }
                if green >= 300 && magenta >= 20 && (leak == nil || magenta > leak!.magenta) { leak = (green, magenta) }
            }
            if let leak {
                outcome = (.leak, leak.green, leak.magenta)
                // 미리보기가 한 박자 늦을 수 있으니 한 번 더 찍어 확인한다.
                if attempt == 0 { await pause(0.6) }
                continue
            }
            outcome = (best.green >= 300 ? .hidden : .unknown, best.green, best.magenta)
            break
        }
        return outcome
    }

    // MARK: 사람에게 묻기

    /// 터미널에서 한 줄 대답을 받는다. seconds 안에 대답이 없으면 nil.
    private func askHuman(_ question: String, seconds: Double) async -> String? {
        print(question, terminator: " ")
        fflush(stdout)
        return await withCheckedContinuation { (c: CheckedContinuation<String?, Never>) in
            let once = Once(c)
            Thread.detachNewThread { once.resume(readLine()) }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { once.resume(nil) }
        }
    }

    // MARK: 본 흐름

    func run() async {
        installSignals()
        startWatchdog()
        say("큐카드 화면 캡처 점검")
        say("큐카드 창이 녹화(화면 캡처)에 잡히는지 잽니다. 몇 초 동안 분홍·초록 무늬가 뜹니다.")
        say("")

        // 권한은 요청하지 않는다. 없으면 알리고 그만둔다.
        guard CGPreflightScreenCaptureAccess() else {
            await finish(.invalid, "이 터미널에 화면 기록 권한이 없어 캡처로 확인할 수 없습니다.", [
                "시스템 설정 > 개인정보 보호 및 보안 > 화면 및 시스템 오디오 녹음에서 이 터미널을 켠 뒤 다시 실행해 주세요.",
                "큐카드 앱 쪽에는 이 권한이 필요 없습니다.",
            ])
        }

        // 1. 큐카드가 켜져 있는지
        guard let pong = await bus.ask("ping", 2.0, heads: ["pong"]) else {
            await finish(.invalid, "큐카드가 켜져 있지 않습니다.", ["큐카드를 켠 뒤 다시 실행해 주세요."])
        }
        // pong:<버전>:<pid>:<창 번호>:<잠금 0|1>
        let fields = pong.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard fields.count >= 5, let pid = Int32(fields[fields.count - 3]), let firstWindow = UInt32(fields[fields.count - 2]) else {
            await finish(.invalid, "큐카드의 대답을 읽지 못했습니다 (\(pong)).")
        }
        let version = fields[1..<(fields.count - 3)].joined(separator: ":")
        summary["app"] = ["version": version, "pid": Int(pid), "window": Int(firstWindow)]
        say("1. 큐카드: 켜져 있습니다 (버전 \(version), 창 번호 \(firstWindow))")
        if fields[fields.count - 1] == "1" {
            await finish(.invalid, "방송 잠금 중에는 점검하지 않습니다.", ["잠금을 풀고 다시 실행해 주세요."])
        }

        // 2. 창과 모니터 찾기 (창을 숨겨 둔 상태일 수 있으니, 꼭 필요한 확인은 무늬를 켠 뒤에 한다)
        let early = WindowInfo.read(firstWindow)
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        } catch {
            await finish(.invalid, "화면 목록을 읽지 못했습니다 (\(error.localizedDescription)).")
        }

        // 무늬를 켜기 전의 모습을 먼저 재 둔다 (원래 화면에 있던 초록·분홍을 빼기 위해).
        if opt.obs {
            for window in obsWindows(content) {
                if let base = await obsCount(window) { obsTargets.append((window, base)) }
            }
        }
        var magentaBefore: Int?
        if let early, let place = Geometry.display(for: early.bounds), let d = content.displays.first(where: { $0.displayID == place.id }) {
            let f = SCContentFilter(display: d, excludingWindows: [])
            if let image = try? await Capture.screenshot(f, Capture.config(width: d.width, height: d.height)), let bitmap = Bitmap(image) {
                magentaBefore = bitmap.count(in: nil, tol: 60).magenta
            }
        }

        // 3. 무늬 켜기
        patternSent = true
        patternStart = Date()
        guard let patternReply = await bus.ask("pattern-on:FF00FF:25", 2.0, heads: ["pattern-on", "pattern-refused"]) else {
            await finish(.invalid, "큐카드가 점검 무늬 요청에 답하지 않았습니다.")
        }
        if Bus.head(patternReply) == "pattern-refused" {
            let reason = Bus.tail(patternReply)
            if reason == "locked" {
                await finish(.invalid, "방송 잠금 중에는 점검하지 않습니다.", ["잠금을 풀고 다시 실행해 주세요."])
            }
            await finish(.invalid, "큐카드가 점검을 거절했습니다 (\(reason)).")
        }
        appID = CGWindowID(UInt32(Bus.tail(patternReply)) ?? firstWindow)
        await pause(0.6)
        guard let app = WindowInfo.read(appID) else {
            await finish(.invalid, "큐카드 창을 찾지 못했습니다 (창 번호 \(appID)).")
        }
        guard app.pid == pid else {
            await finish(.invalid, "큐카드가 알려 준 창 번호가 큐카드의 창이 아닙니다 (창 번호 \(appID)).")
        }
        guard app.onScreen, app.alpha > 0.05, app.bounds.width >= 40, app.bounds.height >= 40 else {
            await finish(.invalid, "큐카드 창이 화면에 떠 있지 않습니다.", ["큐카드를 보이게 한 뒤 다시 실행해 주세요."])
        }
        guard let display = Geometry.display(for: app.bounds),
              let scDisplay = content.displays.first(where: { $0.displayID == display.id }) else {
            await finish(.invalid, "큐카드 창이 있는 모니터를 찾지 못했습니다.")
        }
        displayBounds = display.bounds
        filter = SCContentFilter(display: scDisplay, excludingWindows: [])
        config = Capture.config(width: scDisplay.width, height: scDisplay.height)
        let hiddenText: String
        switch app.sharing {
        case .some(0): hiddenText = "켜짐"
        case .some(let v): hiddenText = "꺼짐 (값 \(v))"
        case .none: hiddenText = "읽지 못함"
        }
        let b = app.bounds
        say("2. 창: \(Geometry.displayName(display.id)) 모니터, 왼쪽에서 \(Int(b.minX - display.bounds.minX)) 위에서 \(Int(b.minY - display.bounds.minY)), 크기 \(Int(b.width))x\(Int(b.height)), 녹화 숨김 설정 \(hiddenText)")
        summary["window"] = [
            "x": Int(b.minX), "y": Int(b.minY), "width": Int(b.width), "height": Int(b.height),
            "layer": app.layer, "alpha": app.alpha, "onScreen": app.onScreen, "sharingState": app.sharing ?? -1,
        ]
        summary["display"] = [
            "id": Int(display.id), "width": scDisplay.width, "height": scDisplay.height, "main": display.id == CGMainDisplayID(),
        ]

        showControl(app: app.bounds, display: display.bounds)
        await pause(0.4)
        guard let strip = WindowInfo.read(controlID), strip.onScreen else {
            await finish(.invalid, "비교용 초록 띠를 띄우지 못했습니다.")
        }
        say("3. 무늬: 큐카드는 분홍, 바로 \(strip.bounds.minY >= app.bounds.maxY ? "아래" : "위")에 비교용 초록 띠를 띄웠습니다")

        // 4. OBS 와 같은 방식으로 두 번 찍기
        say("4. 화면 캡처 (OBS와 같은 방식, \(scDisplay.width)x\(scDisplay.height))")
        guard let streamSample = await measure(.stream) else { await finish(.invalid, problem) }
        say("   연속 캡처: 초록 띠 \(percent(streamSample.control)) 보임 · 분홍 카드 \(percent(streamSample.app, digits: 2)) 보임")
        summary["stream"] = streamSample.json
        guard let stillSample = await measure(.still) else { await finish(.invalid, problem) }
        say("   한 장 캡처: 초록 띠 \(percent(stillSample.control)) 보임 · 분홍 카드 \(percent(stillSample.app, digits: 2)) 보임")
        summary["screenshot"] = stillSample.json
        let beforeText = magentaBefore.map { " (무늬 켜기 전 \(number($0))개)" } ?? ""
        say("   화면 전체의 분홍 픽셀: \(number(max(streamSample.magentaAll, stillSample.magentaAll)))개\(beforeText)")
        if let magentaBefore { summary["magentaBefore"] = magentaBefore }

        var leakReason: String?
        var leakAdvice = "큐카드 창을 녹화하지 않는 모니터로 옮겨서 쓰세요."
        let worstApp = max(streamSample.app, stillSample.app)
        let worstControl = min(streamSample.control, stillSample.control)
        if worstApp > 0.01 {
            leakReason = "큐카드 창이 화면 캡처에 잡힙니다 (큐카드 자리의 \(percent(worstApp))가 분홍으로 찍힘)."
        } else if worstControl < 0.9 {
            await finish(.invalid, "비교용 초록 띠가 캡처에 제대로 안 잡혔습니다 (\(percent(worstControl))).", [
                "캡처가 제대로 되는지 알 수 없어, 큐카드가 숨겨졌는지 판단할 수 없습니다.",
                "초록 띠를 가리는 창이 있으면 치우고 다시 실행해 주세요.",
            ])
        }

        // 5. 노출 확인: 진짜 창을 잠깐 보이게 해서, 이 측정이 그 창을 잡아낼 수 있는지 본다.
        var deep = Deep.off
        if leakReason != nil {
            say("5. 노출 확인: 하지 않음 (이미 캡처에 보임)")
            summary["deep"] = ["status": "off"]
        } else if !opt.deep {
            say("5. 노출 확인: 하지 않음 (--no-deep). 기계 확인만 (노출 단계 건너뜀)")
            deep = .skipped("--no-deep")
            summary["deep"] = ["status": "skipped", "reason": "--no-deep"]
        } else {
            let asked = Date()
            let reply = await bus.ask("expose:2", 2.0, heads: ["expose-on", "expose-refused"])
            if let reply, Bus.head(reply) == "expose-on" {
                await pause(0.5)
                guard let shown = await measure(.still) else { await finish(.invalid, problem) }
                let offReply = await bus.wait(4.5, heads: ["expose-off"])
                let gotOff = offReply != nil
                await pause(0.4)
                // 큐카드는 한 번 드러낸 창을 버리고 새 창(처음부터 숨김)으로 바꾼다. 답에 새 창 번호가 있으면 그 창을 잰다.
                var swapped = false
                if let offReply, let fresh = UInt32(Bus.tail(offReply)), fresh != 0, fresh != appID,
                   let info = WindowInfo.read(fresh), info.pid == pid {
                    appID = CGWindowID(fresh)
                    swapped = true
                }
                guard let back = await measure(.still) else { await finish(.invalid, problem) }
                let restoredSharing = WindowInfo.read(appID)?.sharing
                say("5. 노출 확인: 일부러 잠깐 보이게 하니 분홍 \(percent(shown.app)) 보임 → 다시 숨기니 \(percent(back.app, digits: 2))")
                if !gotOff { say("   (큐카드가 '다시 숨김' 알림을 보내지 않았습니다.)") }
                if let restoredSharing, restoredSharing != 0 {
                    say("   (캡처에는 안 잡히지만 창의 숨김 설정 값이 \(restoredSharing)(으)로 읽힙니다. 큐카드가 대본을 가리면 껐다가 다시 켜 주세요.)")
                }
                summary["deep"] = ["status": "done", "exposed": shown.app, "restored": back.app, "gotOff": gotOff,
                                   "newWindow": swapped, "restoredSharingState": restoredSharing ?? -1]
                if back.app > 0.01 {
                    leakReason = "잠깐 보이게 한 뒤 다시 숨겼는데도 큐카드 창이 캡처에 잡힙니다 (\(percent(back.app)))."
                    leakAdvice = "큐카드를 껐다가 다시 켠 뒤 한 번 더 점검해 주세요."
                } else if shown.app < 0.9 {
                    await finish(.invalid, "큐카드 창을 일부러 보이게 했는데도 캡처에 분홍이 \(percent(shown.app))밖에 안 잡혔습니다.", [
                        "큐카드 창이 다른 창에 가려졌거나 무늬가 그려지지 않은 것 같습니다.",
                        "이 상태에서는 '안 보인다'는 결과를 믿을 수 없습니다.",
                    ])
                } else if min(shown.control, back.control) < 0.9 {
                    await finish(.invalid, "노출 확인 중에 비교용 초록 띠가 캡처에서 사라졌습니다 (\(percent(min(shown.control, back.control)))).")
                } else {
                    deep = .done
                }
            } else {
                let reason: String
                if let reply {
                    reason = "큐카드가 거절함: \(Bus.tail(reply))"
                } else {
                    reason = "큐카드가 답하지 않음"
                    // 답은 못 받았어도 혹시 보이게 바뀌었을 수 있으니, 되돌아올 때까지 기다린다.
                    let left = 3.6 - Date().timeIntervalSince(asked)
                    if left > 0 { await pause(left) }
                }
                say("5. 노출 확인: 기계 확인만 (노출 단계 건너뜀) — \(reason)")
                deep = .skipped(reason)
                summary["deep"] = ["status": "skipped", "reason": reason]
            }
        }

        // 6. OBS 미리보기
        var obs = ObsResult.off
        if !opt.obs {
            say("6. OBS 미리보기: 하지 않음 (--no-obs)")
            summary["obs"] = ["status": "off"]
        } else if obsTargets.isEmpty {
            obs = .absent
            let running = !NSRunningApplication.runningApplications(withBundleIdentifier: opt.obsID).isEmpty
            say("6. OBS 미리보기: 건너뜀 (\(running ? "화면에 떠 있는 OBS 창이 없습니다" : "OBS가 켜져 있지 않습니다"))")
            summary["obs"] = ["status": "absent", "running": running]
        } else {
            await pause(0.3)
            let r = await obsStep()
            obs = r.result
            let counts = "초록 \(number(r.green))픽셀 · 분홍 \(number(r.magenta))픽셀"
            switch r.result {
            case .hidden:
                say("6. OBS 미리보기: \(counts) → OBS 미리보기에서도 안 보임")
                summary["obs"] = ["status": "hidden", "green": r.green, "magenta": r.magenta]
            case .leak:
                say("6. OBS 미리보기: \(counts) → OBS 미리보기에 분홍 카드가 보임")
                summary["obs"] = ["status": "leak", "green": r.green, "magenta": r.magenta]
                if leakReason == nil { leakReason = "OBS 미리보기에 큐카드 창이 보입니다 (분홍 \(number(r.magenta))픽셀)." }
            default:
                say("6. OBS 미리보기: \(counts) → OBS 미리보기로는 판단 못 함 (OBS가 이 화면을 찍고 있지 않거나 창이 가려짐)")
                if r.magenta >= 20 { say("   (초록 띠는 안 보이는데 분홍이 조금 잡혔습니다. OBS 미리보기를 직접 봐 주세요.)") }
                summary["obs"] = ["status": "unknown", "green": r.green, "magenta": r.magenta]
            }
        }

        // 7. 직접 볼 시간, 눈으로 본 것 묻기
        if opt.hold > 0 {
            if Date().timeIntervalSince(patternStart) + Double(opt.hold) > 23 {
                // 큐카드 쪽 무늬가 먼저 꺼지지 않게 시간을 다시 건다.
                _ = await bus.ask("pattern-on:FF00FF:\(min(30, opt.hold + 3))", 1.0, heads: ["pattern-on", "pattern-refused"])
            }
            say("7. \(opt.hold)초 동안 무늬를 그대로 둡니다. OBS 미리보기를 보세요: 초록 띠는 보이고 분홍 카드는 안 보여야 합니다.")
            await pause(Double(opt.hold))
        }
        var eye = "none"
        if opt.interactive && leakReason == nil {
            let answer = await askHuman("분홍 카드가 눈에는 보였습니까? (y/n)", seconds: 15)
            let word = (answer ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if ["y", "yes", "ㅛ", "예", "네", "응"].contains(word) {
                eye = "yes"
            } else if ["n", "no", "ㅜ", "아니오", "아니요", "아니"].contains(word) {
                eye = "no"
            } else {
                if answer == nil { say("") }
                say("   (대답이 없어 눈 확인은 건너뜁니다.)")
            }
        }
        summary["eye"] = eye

        // 결론
        if let leakReason {
            await finish(.leak, leakReason, ["이대로 녹화하면 대본이 영상에 나옵니다.", leakAdvice])
        }
        if eye == "no" {
            await finish(.invalid, "분홍 카드가 눈에도 안 보였다면, 숨김을 확인한 것이 아닙니다.", [
                "큐카드 창이 꺼져 있었거나 다른 창에 가려져 있었습니다. 보이게 한 뒤 다시 실행해 주세요.",
            ])
        }
        var notes: [String] = []
        switch deep {
        case .done: notes.append("진짜 창을 잠깐 보이게 했을 때는 캡처에 잡혔으므로, 이 측정은 믿을 수 있습니다.")
        case .skipped: notes.append("기계 확인만 (노출 단계 건너뜀)")
        case .off: break
        }
        switch obs {
        case .hidden: notes.append("OBS 미리보기에서도 안 보임")
        case .unknown: notes.append("OBS 미리보기로는 판단 못 함 (OBS가 이 화면을 찍고 있지 않거나 창이 가려짐)")
        case .absent: notes.append("OBS 미리보기는 확인하지 않았습니다 (OBS 창 없음).")
        case .off, .leak: break
        }
        if eye == "yes" { notes.append("분홍 카드는 눈에 보였다고 답하셨습니다.") }
        await finish(.pass, "큐카드 창은 화면 캡처에 잡히지 않습니다.", notes)
    }
}

// MARK: 보조

/// 이어 달리기를 한 번만 깨우는 상자 (대답과 시간 초과 중 먼저 온 쪽).
final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<String?, Never>?

    init(_ c: CheckedContinuation<String?, Never>) { continuation = c }

    func resume(_ value: String?) {
        lock.lock()
        let c = continuation
        continuation = nil
        lock.unlock()
        c?.resume(returning: value)
    }
}

/// 결과를 JSON 한 줄로 적는다 (키는 가나다순, 소수는 넷째 자리까지).
enum JSONLine {
    static func text(_ value: Any) -> String {
        switch value {
        case let v as Bool: return v ? "true" : "false"
        case let v as Int: return String(v)
        case let v as Double: return String(format: "%.4f", v)
        case let v as String: return quote(v)
        case let v as [Any]: return "[" + v.map(text).joined(separator: ",") + "]"
        case let v as [String: Any]:
            return "{" + v.keys.sorted().map { quote($0) + ":" + text(v[$0] as Any) }.joined(separator: ",") + "}"
        default: return "null"
        }
    }

    private static func quote(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if u.value < 0x20 {
                    out += String(format: "\\u%04x", u.value)
                } else {
                    out.unicodeScalars.append(u)
                }
            }
        }
        return out + "\""
    }
}
