import Foundation

/// 앱이 받는 명령. 단축키, 창 안 단추, `CueCard --send <이름>` 이 모두 같은 이름을 쓴다.
public enum Command: String, CaseIterable, Sendable {
    case next
    case prev
    case nextSection = "next-section"
    case prevSection = "prev-section"
    /// 처음으로. 시계도 되돌린다.
    case restart
    /// 자동 넘김 켜기/끄기.
    case auto
    /// 말을 듣고 넘기기 켜기/끄기.
    case voice
    /// 숨기기/보이기.
    case hide
    /// 보이기 + 잠금 풀기. 창을 잃어버렸을 때 되찾는 길.
    case show
    /// 방송 잠금 켜기/끄기.
    case lock
    case bigger
    case smaller
    case reload
    case quit
}
