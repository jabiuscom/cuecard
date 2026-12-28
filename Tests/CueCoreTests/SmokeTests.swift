import XCTest
@testable import CueCore

/// 다른 파일들이 기대는 약속: 명령 이름과 Cue 의 계산값.
final class SmokeTests: XCTestCase {
    func testEmpty() {
        XCTAssertTrue(Script.empty.cues.isEmpty)
        XCTAssertTrue(Script.empty.sections.isEmpty)
        XCTAssertEqual(Script.empty.title, "")
    }

    func testCommandNames() {
        // "CueCard --send <이름>" 과 단축키 설명서에 적히는 이름이다.
        XCTAssertEqual(Command.allCases.map(\.rawValue),
                       ["next", "prev", "next-section", "prev-section", "restart", "auto", "voice", "hide", "show", "lock", "bigger", "smaller", "reload", "quit"])
        for command in Command.allCases {
            XCTAssertEqual(Command(rawValue: command.rawValue), command)
        }
        XCTAssertNil(Command(rawValue: "없는 명령"))
    }

    func testSpokenTextJoinsLinesAndSkipsEverythingElse() {
        let cue = parse("[화면] 창 열기\n첫 줄은 *강조*가 있고\n(작게) 둘째 줄\n[쉼 2초]").cues[0]
        XCTAssertEqual(cue.spokenText, "첫 줄은 강조가 있고 둘째 줄")
        XCTAssertTrue(cue.hasSpoken)
        XCTAssertTrue(cue.waitsForPresenter)
        XCTAssertEqual(cue.pauseSeconds, 2)
    }

    func testMatchKeyTellsCuesApart() {
        let script = parse("가\n\n[화면] 가\n\n(가)\n\n[가]\n\n*가*\n\n가\n나\n\n가 나")
        let keys = script.cues.map(\.matchKey)
        // 마지막에서 셋째(*가*)만 첫 큐와 같은 글이다.
        XCTAssertEqual(keys[0], keys[4])
        XCTAssertEqual(Set(keys).count, keys.count - 1)
    }
}
