import AppKit
import SwiftUI
import CueCore

/// 카드 화면을 창을 띄우지 않고 그림 파일로 찍는다.
/// 진짜 창은 화면 캡처에 안 잡히므로, 화면 모양을 눈으로 확인하는 개발용 길은 이것뿐이다.
///
///     CueCard --snapshot out.png [--script 파일] [--index N] [--width W] [--overlay scripts|sections|settings]
///             [--locked] [--auto] [--check human|tool] [--breach] [--unverified] [--no-stamp]
///             [--message 글] [--hotkey-fail] [--font N] [--end]
///             [--empty] [--upcoming N] [--opacity 60...100] [--elapsed 초] [--max-height H]
///             [--missing] [--demo-files] [--backdrop RRGGBB] [--bare] [--system light|dark] [--lang ko|en|ja|zh] [--voice] [--voice-wait]
///
/// 보통은 밝은 바탕 위에 여백을 두고 찍는다(반투명한 카드가 밝은 창 위에 떴을 때의 모습).
/// --bare 는 여백과 바탕 없이 카드만 찍는다. --system 은 macOS 가 밝은/어두운 모드일 때를 흉내 낸다(카드는 언제나 어두워야 한다).
enum Snapshot {
    /// 실행 인자에 --snapshot 이 있으면 그림을 만들고 끝낸다. 없으면 그냥 돌아온다.
    @MainActor static func runIfRequested() {
        let args = CommandLine.arguments
        guard let at = args.firstIndex(of: "--snapshot") else { return }
        guard at + 1 < args.count else { fail("--snapshot 뒤에 그림 파일 경로를 적어 주세요.") }
        let out = URL(fileURLWithPath: args[at + 1])

        func value(_ name: String) -> String? {
            guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        func flag(_ name: String) -> Bool { args.contains(name) }

        if let lang = value("--lang").flatMap(Lang.init) { L10n.lang = lang }

        // 대본: 파일이 있으면 읽고, 없으면 모든 줄 종류가 든 보기 대본을 쓴다.
        var script = demoScript
        if flag("--empty") {
            script = .empty
        } else if let path = value("--script") {
            let url = URL(fileURLWithPath: path)
            guard let data = try? Data(contentsOf: url) else { fail("대본 파일을 읽지 못했습니다: " + path) }
            script = ScriptParser.parse(data, fileName: url.lastPathComponent)
        }

        let width = CGFloat(Double(value("--width") ?? "") ?? 440)
        let end = flag("--end")
        let index = end ? script.cues.count : min(max(0, Int(value("--index") ?? "") ?? 0), max(0, script.cues.count - 1))
        let overlay: Overlay
        switch value("--overlay") {
        case "scripts": overlay = .scripts
        case "sections": overlay = .sections
        case "settings": overlay = .settings
        default: overlay = .none
        }
        let check: CheckMode
        switch value("--check") {
        case "human": check = .human(endsAt: Date().addingTimeInterval(20))
        case "tool": check = .tool(rgb: 0xFF00FF, exposed: false)
        default: check = .off
        }
        let shield: ShieldState = flag("--breach") ? .breach(tr("녹화에 보일 수 있는 창이 있습니다"))
            : flag("--unverified") ? .unverified(tr("숨김 상태를 읽지 못했습니다")) : .ok
        let elapsed = Double(value("--elapsed") ?? "") ?? (index > 0 ? 74 : 0)

        // 설정값은 찍는 동안만 바꾸고 끝나면 되돌린다. 저장된 설정을 건드리지 않으려는 것.
        let state = AppState.shared
        let saved = (state.fontSize, state.opacity, state.previewCount)
        if let v = Double(value("--font") ?? "") { state.fontSize = min(48, max(24, v)) }
        if let v = Double(value("--opacity") ?? "") { state.opacity = min(100, max(60, v)) / 100 }
        if let v = Int(value("--upcoming") ?? "") { state.previewCount = min(2, max(0, v)) }
        if flag("--demo-files") { ScriptsOverlay.previewItems = demoFiles }

        state.preview(script: script, index: index, overlay: overlay, locked: flag("--locked"), autoOn: flag("--auto"),
                      shield: shield, stampCurrent: !flag("--no-stamp"), checkMode: check, message: value("--message"),
                      hotkeyFailures: flag("--hotkey-fail") ? [HotkeyFailure(name: "다음", keys: "⌃⌥⌘↓"), HotkeyFailure(name: "방송 잠금", keys: "⌃⌥⌘C")] : [],
                      started: end || elapsed <= 0 ? nil : Date().addingTimeInterval(-elapsed),
                      finishedElapsed: end ? (elapsed > 0 ? elapsed : 221) : nil, fileMissing: flag("--missing"),
                      checkFailed: flag("--check-failed"),
                      voice: flag("--voice") ? .on(waiting: flag("--voice-wait")) : .off)

        _ = NSApplication.shared
        let maxHeight = Double(value("--max-height") ?? "").map { CGFloat($0) }
        let backdrop: NSColor? = flag("--bare") ? nil : color(value("--backdrop") ?? "DDE0E4")
        let system: NSAppearance? = value("--system").flatMap { NSAppearance(named: $0 == "light" ? .aqua : .darkAqua) }
        let size = render(state: state, width: width, maxHeight: maxHeight, backdrop: backdrop, system: system, to: out)

        (state.fontSize, state.opacity, state.previewCount) = saved
        print("\(size.width)x\(size.height) px  \(out.path)")
        exit(0)
    }

    /// 화면에 올리지 않는 창 안에 카드를 놓고, 2배 크기 그림으로 옮겨 파일에 쓴다.
    @MainActor private static func render(state: AppState, width: CGFloat, maxHeight: CGFloat?, backdrop: NSColor?, system: NSAppearance?, to out: URL) -> (width: Int, height: Int) {
        let margin: CGFloat = backdrop == nil ? 0 : 14
        let height = RootView.fittedHeight(width: width, state: state, maxHeight: maxHeight)
        let host = NSHostingView(rootView: RootView(maxHeightOverride: maxHeight).environmentObject(state))
        host.sizingOptions = []
        host.frame = NSRect(x: margin, y: margin, width: width, height: height)

        // 카드 뒤에 밝은 바탕을 깔아, 반투명한 카드가 밝은 창 위에 떴을 때를 본다.
        let stage = NSView(frame: NSRect(x: 0, y: 0, width: width + margin * 2, height: height + margin * 2))
        stage.wantsLayer = true
        stage.layer?.backgroundColor = (backdrop ?? .clear).cgColor
        stage.addSubview(host)

        let window = NSWindow(contentRect: stage.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.sharingType = .none
        window.isReleasedWhenClosed = false
        if let system { window.appearance = system }
        window.contentView = stage
        // SwiftUI 가 배치를 마치도록 잠깐 돌려 준다. 창은 화면에 올리지 않는다.
        for _ in 0..<3 {
            stage.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        }
        stage.displayIfNeeded()

        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(stage.bounds.width * scale), pixelsHigh: Int(stage.bounds.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { fail("그림 바탕을 만들지 못했습니다.") }
        rep.size = stage.bounds.size
        stage.cacheDisplay(in: stage.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { fail("PNG 로 바꾸지 못했습니다.") }
        do {
            try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
            try png.write(to: out)
        } catch {
            fail("그림 파일을 쓰지 못했습니다: " + error.localizedDescription)
        }
        return (rep.pixelsWide, rep.pixelsHigh)
    }

    private static func color(_ hex: String) -> NSColor {
        let v = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0xDDE0E4
        return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write((message + "\n").data(using: .utf8) ?? Data())
        exit(64)
    }

    // MARK: 보기 자료

    /// 모든 줄 종류가 들어 있는 보기 대본. 대본 읽는 코드와 상관없이 화면만 따로 볼 수 있다.
    static var demoScript: Script {
        func say(_ text: String) -> Line { .spoken([Span(.plain, text)]) }
        let long = "이 큐는 일부러 길게 썼습니다. 한 번에 읽기에는 너무 길어서 글자가 한 단계씩 작아져야 합니다. 그래도 낱말 가운데에서 줄이 바뀌면 안 되고, 카드 밖으로 넘쳐서도 안 됩니다."
        let lines: [[Line]] = [
            [.direction(tag: "장면", text: "얼굴 크게", pause: nil), .note("밝게"), say("안녕하세요, 반갑습니다.")],
            [.spoken([Span(.plain, "오늘은 "), Span(.emphasis, "녹화에 안 찍히는"), Span(.plain, " 대본 창을 "), Span(.breath), Span(.plain, " 보여 드릴게요.")])],
            [.direction(tag: "장면", text: "화면+얼굴", pause: nil), .spoken([Span(.plain, "지금 제 화면에는 대본이 떠 있습니다. "), Span(.breath), Span(.plain, " 여러분 화면에는 없죠.")])],
            [.direction(tag: "화면", text: "텍스트 편집기에서 대본 파일을 열고 첫 줄을 가리키기", pause: nil)],
            [say("대본은 그냥 텍스트 파일입니다."), say("빈 줄 하나가 큐 하나입니다.")],
            [.direction(tag: "화면", text: "한 줄 고치고 저장", pause: nil), .direction(tag: "쉼", text: "", pause: 2)],
            [.direction(tag: "쉼", text: "", pause: 1.5)],
            [.direction(tag: "", text: "카메라 보고 인사", pause: nil), .direction(tag: "자막", text: "구독과 좋아요", pause: nil), .direction(tag: "카메라", text: "렌즈 보기", pause: nil)],
            [.note("웃으며"), say("저도 처음엔 그랬어요.")],
            [say("OBS 33.0.3의 Display Capture로 확인했습니다. TCP/IP나 24/7 같은 글자도 그대로 보입니다.")],
            [say(long)],
            [.direction(tag: "화면", text: "설정 창 열기", pause: nil), say(String(repeating: long + " ", count: 5))],
            [.direction(tag: "장면", text: "얼굴 크게", pause: nil), .spoken([Span(.plain, "도움이 되셨다면 "), Span(.emphasis, "구독"), Span(.plain, " 부탁드립니다.")])],
            // 아래 둘은 까다로운 경우: 긴 꼬리표, 글 없는 지시, 띄어쓰기 없는 긴 낱말, 숨표로 시작하고 끝나는 줄
            [.direction(tag: "나중에 편집에서 잘라낼 부분 표시", text: "여기부터 다시", pause: nil), .direction(tag: "화면", text: "", pause: nil),
             say("https://example.com/a-very-long-address-without-any-space 를 엽니다.")],
            [.spoken([Span(.breath), Span(.plain, "숨표로 시작하고 "), Span(.emphasis, "강조로 끝나는 줄"), Span(.breath)]), .note("잠깐 멈추고 카메라를 본 다음 천천히 다음 말로 넘어가기")],
        ]
        let sectionOf = [0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2]
        let cues = lines.enumerated().map { Cue(id: $0.offset, section: sectionOf[$0.offset], lines: $0.element) }
        return Script(title: "큐카드 소개 영상", targetSeconds: 180,
                      sections: [Section(title: "오프닝", firstCue: 0), Section(title: "시연", firstCue: 2), Section(title: "마무리", firstCue: 12)],
                      cues: cues)
    }

    /// 대본 목록에 넣어 보는 가짜 파일.
    private static var demoFiles: [LibraryItem] {
        let folder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Movies/CueCard")
        let names = ["예시 대본.txt", "듀오컷 소개 영상.txt", "아주 긴 이름을 가진 대본 파일 - 2026년 12월 마지막 주 방송 원고 최종본.md", "질문 답변.txt"]
        return names.enumerated().map { LibraryItem(url: folder.appendingPathComponent($0.element), modified: Date().addingTimeInterval(-Double($0.offset) * 90_000 - 600)) }
    }
}
