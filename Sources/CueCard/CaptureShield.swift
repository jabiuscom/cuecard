import AppKit
import ObjectiveC

/// 이 앱이 만드는 모든 창을 태어날 때부터 화면 녹화에 안 찍히게(sharingType .none) 한다.
/// 파일 고르는 창처럼 시스템이 대신 만드는 창도 같은 문을 지나므로 함께 숨는다.
enum CaptureShield {
    @MainActor private(set) static var installed = false
    /// 일부러 녹화에 보이게 둔 창. 사람 점검의 초록 대조 띠 하나뿐이다.
    @MainActor private static let exempted = NSHashTable<NSWindow>.weakObjects()

    /// 첫 창이 생기기 전에 한 번 부른다. 창을 만드는 기본 함수를 바꿔서, 만들자마자 숨김으로 돌려놓는다.
    @MainActor static func install() {
        guard !installed else { return }
        let sel = #selector(NSWindow.init(contentRect:styleMask:backing:defer:))
        guard let method = class_getInstanceMethod(NSWindow.self, sel) else { return }
        typealias Fn = @convention(c) (AnyObject, Selector, NSRect, UInt, UInt, Bool) -> AnyObject?
        let original = unsafeBitCast(method_getImplementation(method), to: Fn.self)
        let block: @convention(block) (AnyObject, NSRect, UInt, UInt, Bool) -> AnyObject? = { me, rect, style, backing, deferred in
            let window = original(me, sel, rect, style, backing, deferred)
            if Thread.isMainThread {
                MainActor.assumeIsolated { (window as? NSWindow)?.sharingType = .none }
            } else if let made = window as? NSWindow {
                DispatchQueue.main.async { made.sharingType = .none }
            }
            return window
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
        installed = true
    }

    /// 이 창은 숨기지 않는다. 사람 점검의 대조 띠만 쓴다(대본 글자가 없는 창).
    @MainActor static func exempt(_ window: NSWindow) { exempted.add(window) }
    @MainActor static func unexempt(_ window: NSWindow) { exempted.remove(window) }
    @MainActor static func isExempt(_ window: NSWindow) -> Bool { exempted.contains(window) }
    @MainActor static func isExempt(windowNumber: Int) -> Bool { exempted.allObjects.contains { $0.windowNumber == windowNumber } }

    /// 한 번 더 훑는다. 숨김이 풀린 창이 있으면 다시 숨긴다. 점검 중 일부러 드러낸 카드는 그 타이머가 되돌린다.
    @MainActor static func sweep() {
        guard let app = NSApp else { return }
        for window in app.windows where window.sharingType != .none {
            if isExempt(window) { continue }
            if let card = window as? CuePanel, card.isExposed { continue }
            window.sharingType = .none
        }
    }
}
