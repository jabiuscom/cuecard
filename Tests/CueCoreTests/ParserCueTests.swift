import XCTest
@testable import CueCore

/// 규칙 6, 7, 8: 큐 나누기, 섹션, 제목과 알림. 그리고 설명서에 실린 예시 대본.
final class ParserCueTests: XCTestCase {

    // MARK: 큐 (규칙 6)

    func testBlankLineStartsNextCue() {
        let script = parse("하나\n\n둘\n\n셋")
        XCTAssertEqual(script.cues.map(\.lines), [[say("하나")], [say("둘")], [say("셋")]])
    }

    func testCueKeepsWrittenOrderAndMixesLineTypes() {
        let script = parse("[화면] 설정 창 열기\n여기를 누릅니다.\n(천천히) 그리고 기다립니다.\n[쉼 2초]")
        XCTAssertEqual(script.cues.count, 1)
        XCTAssertEqual(script.cues[0].lines, [
            direct("화면", "설정 창 열기"),
            say("여기를 누릅니다."),
            .note("천천히"),
            say("그리고 기다립니다."),
            rest(2),
        ])
    }

    func testCueIdIsItsIndex() {
        let script = parse("# 가\n하나\n\n// 주석\n\n둘\n# 나\n\n셋\n\n@속도: 300\n\n넷")
        XCTAssertEqual(script.cues.map(\.id), [0, 1, 2, 3])
        XCTAssertEqual(script.cues.count, 4)
    }

    func testIgnoredLinesAloneMakeNoCue() {
        let script = parse("// 주석\n@제목: 제목\n#\n\\\n()\n\n진짜 큐")
        XCTAssertEqual(script.cues.map(\.lines), [[say("진짜 큐")]])
    }

    func testCueSectionIsLastHeadingAbove() {
        let script = parse("머리말\n\n# 하나\n가\n\n나\n\n# 둘\n다")
        XCTAssertEqual(script.cues.map(\.section), [nil, 0, 0, 1])
    }

    func testCueHelpersFromParsedLines() {
        let script = parse("말만\n\n[화면] 지시만\n\n[쉼 2초]\n\n말하고\n[쉼 1.5초]\n[쉼]\n\n(메모만)")
        XCTAssertEqual(script.cues.map(\.hasSpoken), [true, false, false, true, false])
        XCTAssertEqual(script.cues.map(\.waitsForPresenter), [false, true, false, false, false])
        XCTAssertEqual(script.cues.map(\.pauseSeconds), [0, 0, 2, 2.5, 0])
    }

    // MARK: 섹션 (규칙 7)

    func testSectionFirstCue() {
        let script = parse("# 하나\n가\n\n나\n\n# 둘\n다\n\n# 셋\n라")
        XCTAssertEqual(script.sections, [
            Section(title: "하나", firstCue: 0),
            Section(title: "둘", firstCue: 2),
            Section(title: "셋", firstCue: 3),
        ])
    }

    func testSectionAfterLeadingCues() {
        let script = parse("머리말 하나\n\n머리말 둘\n\n# 본론\n가")
        XCTAssertEqual(script.sections, [Section(title: "본론", firstCue: 2)])
    }

    func testEmptySectionsAreKeptAndPointAtNextCue() {
        let script = parse("# 빈 섹션\n\n# 또 빈 섹션\n# 진짜\n가\n\n나")
        XCTAssertEqual(script.sections, [
            Section(title: "빈 섹션", firstCue: 0),
            Section(title: "또 빈 섹션", firstCue: 0),
            Section(title: "진짜", firstCue: 0),
        ])
        XCTAssertEqual(script.cues.map(\.section), [2, 2])
    }

    func testHeadingsAtEndPointPastLastCue() {
        let script = parse("# 처음\n가\n\n나\n\n# 끝\n\n# 맨 끝")
        XCTAssertEqual(script.cues.count, 2)
        XCTAssertEqual(script.sections, [
            Section(title: "처음", firstCue: 0),
            Section(title: "끝", firstCue: 2),
            Section(title: "맨 끝", firstCue: 2),
        ])
    }

    func testSectionWithOnlyCommentsIsEmpty() {
        let script = parse("# 하나\n// 나중에 쓸 곳\n@속도: 300\n\n# 둘\n가")
        XCTAssertEqual(script.sections, [Section(title: "하나", firstCue: 0), Section(title: "둘", firstCue: 0)])
        XCTAssertEqual(script.cues.map(\.section), [1])
    }

    // MARK: 제목과 알림 (규칙 8)

    func testNoCuesWarning() {
        XCTAssertEqual(parse("").warnings, ["읽을 큐가 없습니다."])
        XCTAssertEqual(parse("\n\n   \n").warnings, ["읽을 큐가 없습니다."])
        XCTAssertEqual(parse("// 주석뿐\n@제목: 제목뿐\n# 섹션뿐").warnings, ["읽을 큐가 없습니다."])
        XCTAssertEqual(parse("가").warnings, [])
    }

    func testLongCueWarning() {
        let ninety = String(repeating: "가", count: 90)
        XCTAssertEqual(parse(ninety).warnings, [])
        XCTAssertEqual(parse(ninety + "나").warnings, ["큐 1번이 깁니다 (91자). 빈 줄로 나누면 읽기 쉽습니다."])
    }

    func testLongCueWarningNamesTheCueAndCountsOnlySpokenText() {
        let long = String(repeating: "가나다라마 ", count: 20)   // 줄 끝 빈칸을 떼면 119자
        let direction = "[화면] " + String(repeating: "아주 긴 지시 ", count: 30)
        let script = parse("짧은 큐\n\n\(direction)\n\n\(long)\n\n또 짧은 큐")
        XCTAssertEqual(script.cues.count, 4)
        XCTAssertEqual(script.warnings, ["큐 3번이 깁니다 (119자). 빈 줄로 나누면 읽기 쉽습니다."])
    }

    func testLongCueCountsAllSpokenLinesOfTheCue() {
        let line = String(repeating: "가", count: 45)
        // 두 줄이 빈칸 하나로 이어져 91자.
        XCTAssertEqual(parse("\(line)\n\(line)").warnings, ["큐 1번이 깁니다 (91자). 빈 줄로 나누면 읽기 쉽습니다."])
        XCTAssertEqual(parse("\(line)\n\n\(line)").warnings, [])
    }

    func testWarningsKeepFileOrder() {
        let long = String(repeating: "가", count: 100)
        let script = parse("@메모: 하나\n\(long)\n\n@색: 파랑\n짧은 큐")
        XCTAssertEqual(script.warnings, [
            "알 수 없는 설정: @메모",
            "큐 1번이 깁니다 (100자). 빈 줄로 나누면 읽기 쉽습니다.",
            "알 수 없는 설정: @색",
        ])
    }

    // MARK: 설명서의 예시 대본

    /// 설명서 "Script format" 에 실린 예시(오른쪽 설명은 뺀 것). 빈 줄이 없으므로 큐는 하나다.
    private let specExample = """
    @제목: 듀오컷 소개 영상
    # 오프닝
    안녕하세요.
    [화면] 설정 창 열기
    [카메라 보고 인사]
    [쉼 2초]
    [쉼] 2초
    (웃으며) 저도 그랬어요.
    오늘은 *절반*으로 / 줄여요.
    // 틀리면 여기만 다시
    """

    func testSpecExample() {
        let script = parse(specExample, file: "예시.txt")
        XCTAssertEqual(script.title, "듀오컷 소개 영상")
        XCTAssertNil(script.charsPerMinute)
        XCTAssertNil(script.targetSeconds)
        XCTAssertEqual(script.sections, [Section(title: "오프닝", firstCue: 0)])
        XCTAssertEqual(script.warnings, [])
        XCTAssertEqual(script.cues.count, 1)
        XCTAssertEqual(script.cues[0], Cue(id: 0, section: 0, lines: [
            say("안녕하세요."),
            direct("화면", "설정 창 열기"),
            direct("카메라", "보고 인사"),
            rest(2),
            rest(2),
            .note("웃으며"),
            say("저도 그랬어요."),
            .spoken([plain("오늘은 "), strong("절반"), plain("으로 "), breath, plain(" 줄여요.")]),
        ]))
        XCTAssertEqual(script.cues[0].pauseSeconds, 4)
        XCTAssertTrue(script.cues[0].waitsForPresenter)
    }

    func testSpecExampleWithCRLFAndBOMIsTheSame() {
        let windows = "\u{FEFF}" + specExample.replacingOccurrences(of: "\n", with: "\r\n")
        XCTAssertEqual(parse(windows, file: "예시.txt"), parse(specExample, file: "예시.txt"))
        XCTAssertEqual(ScriptParser.parse(Data([0xEF, 0xBB, 0xBF]) + Data(specExample.utf8), fileName: "예시.txt"), parse(specExample, file: "예시.txt"))
    }

    func testSpecExampleSplitIntoCues() {
        let text = """
        @제목: 듀오컷 소개 영상
        @속도: 290
        @목표: 3분

        # 오프닝

        안녕하세요.

        [화면] 설정 창 열기
        [카메라 보고 인사]

        [쉼 2초]

        # 본론
        (웃으며) 저도 그랬어요.

        // 틀리면 여기만 다시
        오늘은 *절반*으로 / 줄여요.

        [쉼] 2초
        """
        let script = parse(text, file: "예시.txt")
        XCTAssertEqual(script.title, "듀오컷 소개 영상")
        XCTAssertEqual(script.charsPerMinute, 290)
        XCTAssertEqual(script.targetSeconds, 180)
        XCTAssertEqual(script.warnings, [])
        XCTAssertEqual(script.sections, [Section(title: "오프닝", firstCue: 0), Section(title: "본론", firstCue: 3)])
        XCTAssertEqual(script.cues, [
            Cue(id: 0, section: 0, lines: [say("안녕하세요.")]),
            Cue(id: 1, section: 0, lines: [direct("화면", "설정 창 열기"), direct("카메라", "보고 인사")]),
            Cue(id: 2, section: 0, lines: [rest(2)]),
            Cue(id: 3, section: 1, lines: [.note("웃으며"), say("저도 그랬어요.")]),
            Cue(id: 4, section: 1, lines: [.spoken([plain("오늘은 "), strong("절반"), plain("으로 "), breath, plain(" 줄여요.")])]),
            Cue(id: 5, section: 1, lines: [rest(2)]),
        ])
    }

    /// 앱에 같이 들어가는 예시 대본. 처음 켰을 때 알림이 뜨면 안 되고, 말과 지시가 모두 들어 있어야 한다.
    func testBundledExampleParsesCleanly() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("Examples").appendingPathComponent("예시 대본.txt")
        guard let data = try? Data(contentsOf: url) else { throw XCTSkip("예시 대본이 아직 없다: \(url.path)") }
        let script = ScriptParser.parse(data, fileName: url.lastPathComponent)
        XCTAssertEqual(script.warnings, [], "예시 대본에 알림이 있다")
        XCTAssertGreaterThan(script.cues.count, 1)
        let lines = script.cues.flatMap(\.lines)
        XCTAssertTrue(lines.contains { if case .spoken = $0 { return true } else { return false } }, "읽을 말이 없다")
        XCTAssertTrue(lines.contains { if case .direction = $0 { return true } else { return false } }, "지시가 없다")
    }
}
