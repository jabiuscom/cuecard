import XCTest
@testable import CueCore

// 시험에서 같이 쓰는 작은 도구.

func parse(_ text: String, file: String = "시험 대본.txt") -> Script {
    ScriptParser.parse(text: text, fileName: file)
}

/// 모든 큐의 줄을 차례로 편 것.
func allLines(_ text: String) -> [Line] {
    parse(text).cues.flatMap(\.lines)
}

/// 읽을 말 한 줄짜리 대본의 조각들. 줄이 하나가 아니거나 읽을 말이 아니면 시험이 실패한다.
func spans(_ text: String, file: StaticString = #filePath, line: UInt = #line) -> [Span] {
    let lines = allLines(text)
    guard lines.count == 1, case .spoken(let spans) = lines[0] else {
        XCTFail("읽을 말 한 줄이어야 한다: \(lines)", file: file, line: line)
        return []
    }
    return spans
}

func plain(_ text: String) -> Span { Span(.plain, text) }
func strong(_ text: String) -> Span { Span(.emphasis, text) }
let breath = Span(.breath)

/// 강조도 숨표도 없는 읽을 말 한 줄.
func say(_ text: String) -> Line { .spoken([Span(.plain, text)]) }
func direct(_ tag: String, _ text: String) -> Line { .direction(tag: tag, text: text, pause: nil) }
func rest(_ seconds: Double) -> Line { .direction(tag: "쉼", text: "", pause: seconds) }

/// 읽을 말 큐 n 개와, 주어진 자리에서 시작하는 섹션으로 대본을 손으로 만든다.
func makeScript(cues count: Int, sections starts: [Int] = []) -> Script {
    let sections = starts.enumerated().map { Section(title: "섹션 \($0.offset + 1)", firstCue: $0.element) }
    let cues = (0..<count).map { i -> Cue in
        let section = starts.lastIndex { $0 <= i }
        return Cue(id: i, section: section, lines: [say("큐 \(i + 1)")])
    }
    return Script(title: "손으로 만든 대본", sections: sections, cues: cues)
}

/// 씨앗이 같으면 늘 같은 수를 내는 난수. 시험을 돌릴 때마다 같은 글을 만든다.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state >> 33
    }
    mutating func below(_ limit: Int) -> Int { Int(next() % UInt64(max(limit, 1))) }
}
