import AppKit
import CueCore

/// 앱의 판 번호. 앱 묶음 없이 실행 파일만 돌릴 때는 "dev".
enum AppInfo {
    static let version: String = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "dev"
}

/// 키보드 글쇠를 조용히 버리는 앱 객체.
/// 이 앱은 키보드를 받는 창이 없다. 그런 채로 앱이 앞에 나와 있으면(Finder 에서 막 켰을 때) 글쇠를 누를 때마다
/// macOS 가 '띵' 소리를 낸다. 소리가 녹화에 들어가지 않게, 받을 창이 없을 때의 글쇠는 여기서 버린다.
/// 파일 고르는 창이 떠 있을 때는 그 창이 글쇠를 받으므로 그대로 넘긴다.
final class CueApplication: NSApplication {
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown || event.type == .keyUp, keyWindow == nil { return }
        super.sendEvent(event)
    }
}

/// 시작점.
///   CueCard                 카드를 띄운다. 이미 켜져 있으면 그쪽을 보이게 하고 끝낸다
///   CueCard --send <명령>    켜져 있는 앱에 명령을 보내고 끝낸다 (버튼 장치, 터미널용)
///   CueCard --version       판 번호를 찍는다
@main enum Entry {
    @MainActor static func main() {
        L10n.lang = Prefs.string(.language).flatMap(Lang.init) ?? .system    // 글을 하나라도 만들기 전에 언어부터 정한다
        Snapshot.runIfRequested()
        let arguments = Array(CommandLine.arguments.dropFirst())

        if arguments.contains("--version") {
            print("CueCard \(AppInfo.version)")
            exit(0)
        }

        // 명령 보내기: 창도 앱도 만들지 않고 알림 하나만 보낸다.
        if let at = arguments.firstIndex(of: "--send") {
            guard arguments.count > at + 1, let command = Command(rawValue: arguments[at + 1]) else {
                let names = Command.allCases.map(\.rawValue).joined(separator: ", ")
                FileHandle.standardError.write(Data((tr("쓸 수 있는 명령: %1", names) + "\n").utf8))
                exit(64)
            }
            Remote.send(command)
            exit(0)
        }

        // 하나만 켠다. 두 번째로 켜면 먼저 켠 쪽의 카드를 보이게(잠금도 풀고) 하고 물러난다.
        if anotherIsRunning() {
            Remote.send(.show)
            exit(0)
        }

        CaptureShield.install()                         // 첫 창이 생기기 전에: 모든 창이 녹화 숨김으로 태어난다
        let app = CueApplication.shared                 // 처음 부를 때 이 종류로 만들어진다
        let delegate = AppDelegate()
        app.delegate = delegate                         // 약한 참조지만 run() 이 돌아오지 않으니 delegate 는 살아 있다
        app.setActivationPolicy(.accessory)             // Dock 아이콘도 메뉴 막대 이름도 없다
        app.run()
    }

    /// 같은 앱이 이미 켜져 있는가. 앱 묶음이면 묶음 이름으로, 실행 파일만이면 파일 경로로 찾는다.
    private static func anotherIsRunning() -> Bool {
        let me = ProcessInfo.processInfo.processIdentifier
        if let id = Bundle.main.bundleIdentifier {
            return NSRunningApplication.runningApplications(withBundleIdentifier: id).contains { $0.processIdentifier != me && !$0.isTerminated }
        }
        guard let mine = Bundle.main.executableURL?.resolvingSymlinksInPath().path else { return false }
        return NSWorkspace.shared.runningApplications.contains {
            $0.processIdentifier != me && !$0.isTerminated && $0.executableURL?.resolvingSymlinksInPath().path == mine
        }
    }
}
