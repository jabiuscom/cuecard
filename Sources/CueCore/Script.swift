import Foundation

// 대본 데이터. 화면도 창도 모르는 순수한 값이라 따로 시험할 수 있다.

/// 읽을 말 한 줄 안의 조각.
public struct Span: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case plain, emphasis, breath }
    public var kind: Kind
    /// breath 는 빈 글자.
    public var text: String
    public init(_ kind: Kind, _ text: String = "") { self.kind = kind; self.text = text }
}

/// 큐 안의 한 줄.
public enum Line: Equatable, Sendable {
    /// 읽을 말.
    case spoken([Span])
    /// 지시. tag 는 대괄호 안의 이름(화면, 장면, 카메라, 자막, 쉼 …)이고 비어 있으면 일반 지시. pause 는 쉼 지시의 초.
    case direction(tag: String, text: String, pause: Double?)
    /// (웃으며) 같은 연기 메모.
    case note(String)
}

/// 단추 한 번에 보이는 한 덩어리. 빈 줄이 큐를 나눈다.
public struct Cue: Equatable, Identifiable, Sendable {
    /// 0부터. cues 배열의 자리와 같다.
    public var id: Int
    /// sections 배열의 자리. 첫 제목 앞에 있으면 nil.
    public var section: Int?
    public var lines: [Line]
    public init(id: Int, section: Int?, lines: [Line]) { self.id = id; self.section = section; self.lines = lines }
}

public extension Cue {
    /// 읽을 말만 이어 붙인 글.
    var spokenText: String {
        lines.compactMap { line -> String? in
            guard case .spoken(let spans) = line else { return nil }
            return spans.filter { $0.kind != .breath }.map(\.text).joined()
        }.joined(separator: " ")
    }
    var hasSpoken: Bool { lines.contains { if case .spoken = $0 { return true } else { return false } } }
    /// 쉼이 아닌 지시가 하나라도 있으면 true. 자동 넘김은 여기서 멈추고 진행자를 기다린다.
    var waitsForPresenter: Bool {
        lines.contains { if case .direction(_, _, let pause) = $0 { return pause == nil } else { return false } }
    }
    /// 큐 안 쉼 지시의 초를 더한 값.
    var pauseSeconds: Double {
        lines.reduce(0) { sum, line in if case .direction(_, _, let pause?) = line { return sum + pause } else { return sum } }
    }
    /// 파일을 다시 읽었을 때 같은 큐를 찾는 열쇠.
    var matchKey: String {
        lines.map { line -> String in
            switch line {
            case .spoken(let spans): return spans.map(\.text).joined()
            case .direction(let tag, let text, _): return "[" + tag + "]" + text
            case .note(let text): return "(" + text + ")"
            }
        }.joined(separator: "\n")
    }
}

/// # 로 시작하는 제목. 건너뛰기의 목표이고 큐는 아니다.
public struct Section: Equatable, Sendable {
    public var title: String
    /// 이 섹션의 첫 큐. 큐가 없는 섹션이면 다음 큐의 자리(끝이면 cues.count).
    public var firstCue: Int
    public init(title: String, firstCue: Int) { self.title = title; self.firstCue = firstCue }
}

public struct Script: Equatable, Sendable {
    /// @제목 이 없으면 파일 이름(확장자 뺌).
    public var title: String
    /// @속도 (분당 글자 수, 180...400). 없으면 nil.
    public var charsPerMinute: Int?
    /// @목표 (초). 없으면 nil.
    public var targetSeconds: Int?
    public var sections: [Section]
    public var cues: [Cue]
    /// 고치면 좋은 점. 오류가 아니라 알림이다.
    public var warnings: [String]
    public init(title: String, charsPerMinute: Int? = nil, targetSeconds: Int? = nil, sections: [Section] = [], cues: [Cue] = [], warnings: [String] = []) {
        self.title = title; self.charsPerMinute = charsPerMinute; self.targetSeconds = targetSeconds
        self.sections = sections; self.cues = cues; self.warnings = warnings
    }
    public static let empty = Script(title: "")
}
