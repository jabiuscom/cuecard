import Foundation
import CueCore

/// 다른 프로세스와 주고받는 길(시스템 알림). 권한이 필요 없고 앱을 앞으로 가져오지 않는다.
/// 버튼 장치나 터미널에서 `CueCard --send next` 처럼 쓴다.
enum Remote {
    /// 알림 이름의 앞부분. 시험할 때는 CUECARD_BUS=<이름> 으로 바꿔서 진짜 앱과 섞이지 않게 한다.
    static let prefix: String = {
        let p = ProcessInfo.processInfo.environment["CUECARD_BUS"] ?? ""
        return p.isEmpty ? "local.cuecard" : p
    }()
    /// 명령이 오는 길. 내용은 Command 의 이름이다.
    static var commandName: Notification.Name { Notification.Name(prefix + ".command") }
    /// 점검 도구(cuecard-verify)가 말을 거는 길.
    static var verifyName: Notification.Name { Notification.Name(prefix + ".verify") }
    /// 점검 도구에게 답하는 길.
    static var replyName: Notification.Name { Notification.Name(prefix + ".reply") }

    /// 켜져 있는 앱에 명령을 보낸다. NSApplication 없이도 된다.
    static func send(_ command: Command) { post(commandName, command.rawValue) }

    static func post(_ name: Notification.Name, _ text: String) {
        DistributedNotificationCenter.default().postNotificationName(name, object: text, userInfo: nil, deliverImmediately: true)
    }

    /// 이름으로 오는 글을 받는다. 앱이 뒤에 있어도 바로 받는다(.deliverImmediately).
    @MainActor static func listen(_ name: Notification.Name, _ handler: @escaping @MainActor (String) -> Void) {
        let listener = Listener(handler)
        listeners.append(listener)
        DistributedNotificationCenter.default().addObserver(listener, selector: #selector(Listener.got(_:)), name: name, object: nil, suspensionBehavior: .deliverImmediately)
    }

    @MainActor static func stopListening() {
        for listener in listeners { DistributedNotificationCenter.default().removeObserver(listener) }
        listeners.removeAll()
    }

    @MainActor private static var listeners: [Listener] = []

    /// 알림 하나를 받아 메인에서 넘겨준다.
    private final class Listener: NSObject {
        let handler: @MainActor (String) -> Void
        init(_ handler: @escaping @MainActor (String) -> Void) { self.handler = handler }
        @objc func got(_ note: Notification) {
            // 글이 아니거나 너무 긴 것은 버린다.
            guard let text = note.object as? String, text.count <= 200 else { return }
            let handler = self.handler
            if Thread.isMainThread { MainActor.assumeIsolated { handler(text) } }
            else { DispatchQueue.main.async { MainActor.assumeIsolated { handler(text) } } }
        }
    }
}
