import XCTest
@testable import CueCore

/// 아무 글이나 넣어도 멈추지 않고, 나온 대본이 약속을 지키는지 본다. 씨앗이 정해져 있어 늘 같은 글로 시험한다.
final class FuzzTests: XCTestCase {
    /// 표시 글자와 그 주변에서 탈이 나기 쉬운 조각들.
    private let pieces: [String] = [
        "*", "**", "＊", "/", "//", " / ", " /", "\\", "\\*", "\\/",
        "[", "]", "［", "］", "【", "】", "(", ")", "（", "）",
        "#", "##", "＃", "@", "＠", ":", "：",
        " ", "  ", "\t", "\u{3000}", "\u{00A0}", "\u{200B}", "\u{FEFF}", "\u{0}",
        "\n", "\n\n", "\r", "\r\n", "\u{2028}",
        "쉼", "화면", "장면", "카메라", "자막", "제목", "속도", "목표",
        "초", "분", "시간", "s", "sec", "min",
        "0", "2", "1.5", "290", ".", "99999999999999999999999999999999",
        "가", "나다", "a", "Z", "안녕하세요.",
        "\u{0301}", "\u{200D}", "\u{FE0F}", "\u{20E3}", "\u{3164}", "👨‍👩‍👧", "🇰🇷", "한".decomposedStringWithCanonicalMapping,
        // 줄 맨 앞에 오는 표시와 자주 쓰는 모양
        "\n[", "\n(", "\n# ", "\n@", "\n//", "\n\\", "[쉼 2초]", "[쉼] ", "[화면] ", "(웃으며) ", "@속도: ", "@목표: ", "@제목: ",
    ]

    private func randomText(_ random: inout SeededRandom) -> String {
        var text = ""
        for _ in 0..<random.below(40) { text += pieces[random.below(pieces.count)] }
        return text
    }

    private func hasOuterSpace(_ text: String) -> Bool {
        (text.first.map(Mark.isSpace) ?? false) || (text.last.map(Mark.isSpace) ?? false)
    }

    /// 어떤 대본이든 지켜야 하는 것들. 큐가 아주 많은 대본은 자리 옮기기를 몇 자리만 본다.
    private func assertSound(_ script: Script, _ source: @autoclosure () -> String, file: StaticString = #filePath, line: UInt = #line) {
        func fail(_ what: String) {
            XCTFail("\(what)\n글: \(source().debugDescription)", file: file, line: line)
        }
        let count = script.cues.count

        // 큐
        var lastSection = -1
        for (i, cue) in script.cues.enumerated() {
            if cue.id != i { fail("큐 번호가 자리와 다르다") }
            if cue.lines.isEmpty { fail("빈 큐") }
            if let section = cue.section {
                if !script.sections.indices.contains(section) { fail("없는 섹션을 가리킨다") }
                if section < lastSection { fail("섹션이 거꾸로 간다") }
                lastSection = section
                if script.sections.indices.contains(section), script.sections[section].firstCue > i { fail("섹션의 첫 큐가 이 큐보다 뒤다") }
            } else if lastSection >= 0 {
                fail("섹션 안에 섹션 없는 큐가 있다")
            }
            for item in cue.lines {
                switch item {
                case .spoken(let spans):
                    if spans.isEmpty { fail("조각 없는 읽을 말") }
                    for (k, span) in spans.enumerated() {
                        if span.kind == .breath {
                            if !span.text.isEmpty { fail("숨표에 글자가 있다") }
                        } else {
                            if span.text.isEmpty { fail("빈 조각") }
                            if k > 0, spans[k - 1].kind == span.kind { fail("같은 종류의 조각이 이어진다") }
                        }
                        if span.text.unicodeScalars.contains(where: { $0.value == 0x0A || $0.value == 0x0D || $0.value == 0 }) { fail("조각에 줄바꿈이 있다") }
                    }
                case .direction(let tag, let text, let pause):
                    if tag == "쉼" {
                        guard let pause else { fail("쉼에 초가 없다"); break }
                        if !(pause.isFinite && pause >= 0 && pause <= 3600) { fail("쉼의 초가 이상하다: \(pause)") }
                        if !text.isEmpty { fail("쉼에 글이 있다") }
                    } else if pause != nil {
                        fail("쉼이 아닌 지시에 초가 있다")
                    }
                    if hasOuterSpace(tag) || hasOuterSpace(text) { fail("지시 앞뒤에 빈칸이 있다") }
                case .note(let text):
                    if text.isEmpty { fail("빈 메모") }
                    if hasOuterSpace(text) { fail("메모 앞뒤에 빈칸이 있다") }
                }
            }
        }

        // 섹션
        var lastStart = 0
        for section in script.sections {
            if section.title.isEmpty || hasOuterSpace(section.title) { fail("섹션 제목이 비었거나 앞뒤에 빈칸이 있다") }
            if !(0...count).contains(section.firstCue) { fail("섹션의 첫 큐가 범위 밖이다") }
            if section.firstCue < lastStart { fail("섹션의 첫 큐가 거꾸로 간다") }
            lastStart = section.firstCue
        }

        // 설정과 알림
        if let cpm = script.charsPerMinute, !(180...400).contains(cpm) { fail("속도가 범위 밖이다: \(cpm)") }
        if let target = script.targetSeconds, target <= 0 { fail("목표가 0 이하이다") }
        if script.warnings.contains("읽을 큐가 없습니다.") != script.cues.isEmpty { fail("'읽을 큐가 없습니다' 알림이 맞지 않는다") }
        if Set(script.warnings).count != script.warnings.count { fail("같은 알림이 두 번 있다") }

        // 자리 옮기기와 시간
        let starts = count <= 60 ? Array(0...count) : [0, 1, count / 2, count - 1, count]
        for start in starts {
            for command in Command.allCases {
                var playhead = Playhead(index: start)
                let moved = playhead.apply(command, in: script)
                if !(0...count).contains(playhead.index) { fail("자리가 범위 밖이다: \(command) @\(start)") }
                if moved != (playhead.index != start) { fail("돌려준 값이 틀리다: \(command) @\(start)") }
            }
            if Playhead.relocate(start, from: script, to: script) != start { fail("같은 대본인데 자리가 바뀐다: \(start)") }
            let remaining = Pacing.estimate(script, cpm: 280, from: start)
            if !(remaining.isFinite && remaining >= 0) { fail("남은 시간이 이상하다: \(remaining)") }
        }
        for cue in script.cues {
            let seconds = Pacing.seconds(for: cue, cpm: 280)
            if !(seconds.isFinite && seconds >= 0) { fail("큐 시간이 이상하다: \(seconds)") }
        }
    }

    // MARK: 시험

    func testRandomMarkerStrings() {
        var random = SeededRandom(seed: 20261228)
        var withCues = 0
        var kinds = Set<String>()
        var previous = Script.empty
        for _ in 0..<600 {
            let text = randomText(&random)
            let script = parse(text)
            assertSound(script, text)
            XCTAssertEqual(parse(text), script, "같은 글은 같은 대본이 되어야 한다")
            // 앞의 글에서 이 글로 파일이 바뀌었다고 치고 자리를 찾는다.
            for index in 0...previous.cues.count {
                let moved = Playhead.relocate(index, from: previous, to: script)
                XCTAssertTrue((0...script.cues.count).contains(moved), "다시 읽은 뒤 자리가 범위 밖이다")
            }
            previous = script
            if !script.cues.isEmpty { withCues += 1 }
            for line in script.cues.flatMap(\.lines) {
                switch line {
                case .spoken(let spans):
                    kinds.insert("spoken")
                    for span in spans { kinds.insert("span-\(span.kind)") }
                case .direction(_, _, let pause): kinds.insert(pause == nil ? "direction" : "pause")
                case .note: kinds.insert("note")
                }
            }
            if !script.sections.isEmpty { kinds.insert("section") }
            if script.charsPerMinute != nil || script.targetSeconds != nil { kinds.insert("metadata") }
        }
        // 시험 글이 한쪽으로 쏠리지 않았는지 본다.
        XCTAssertGreaterThan(withCues, 300)
        for kind in ["spoken", "span-plain", "span-emphasis", "span-breath", "direction", "pause", "note", "section", "metadata"] {
            XCTAssertTrue(kinds.contains(kind), "시험 글에 \(kind) 이(가) 한 번도 안 나왔다")
        }
    }

    func testRandomLinesStartingWithEachMarker() {
        // 줄 맨 앞에 표시 글자가 오는 글만 따로 만든다.
        var random = SeededRandom(seed: 7)
        let starts = ["[", "［", "【", "(", "（", "#", "＃", "@", "＠", "//", "\\", "*", "/", "[쉼", "[화면", "@속도", "@목표", "@제목"]
        for _ in 0..<400 {
            var text = ""
            for _ in 0...random.below(6) {
                text += starts[random.below(starts.count)] + randomText(&random) + (random.below(3) == 0 ? "\n\n" : "\n")
            }
            assertSound(parse(text), text)
        }
    }

    func testRandomBytes() {
        var random = SeededRandom(seed: 949)
        let spicy: [UInt8] = [0x00, 0x0A, 0x0D, 0x20, 0x5B, 0x5D, 0x2A, 0x2F, 0x5C, 0x40, 0x23, 0x28, 0x29, 0x3A,
                              0xEF, 0xBB, 0xBF, 0xFF, 0xFE, 0xD8, 0xDC, 0x80, 0xBE, 0xC8, 0xB3, 0xE7, 0xEA, 0xB0, 0x81, 0xA4, 0xC1]
        var readable = 0
        var unreadable = 0
        for round in 0..<400 {
            var bytes: [UInt8] = []
            for _ in 0..<random.below(48) {
                bytes.append(round % 2 == 0 ? UInt8(random.below(256)) : spicy[random.below(spicy.count)])
            }
            let script = ScriptParser.parse(Data(bytes), fileName: "아무 바이트.txt")
            if script.warnings == [ScriptParser.Warning.unreadable] {
                unreadable += 1
                XCTAssertNil(ScriptParser.decode(Data(bytes)))
                XCTAssertTrue(script.cues.isEmpty && script.sections.isEmpty, "\(bytes)")
                XCTAssertEqual(script.title, "아무 바이트")
            } else {
                readable += 1
                XCTAssertNotNil(ScriptParser.decode(Data(bytes)))
                assertSound(script, "\(bytes)")
            }
        }
        // 읽히는 바이트와 안 읽히는 바이트가 모두 시험에 들어 있어야 한다.
        XCTAssertGreaterThan(readable, 20)
        XCTAssertGreaterThan(unreadable, 20)
    }

    func testEverySingleAndPairOfPieces() {
        // 조각 하나, 그리고 두 조각을 이은 모든 글.
        for a in pieces {
            assertSound(parse(a), a)
            for b in pieces {
                assertSound(parse(a + b), a + b)
            }
        }
    }

    func testVeryLongLines() {
        let texts = [
            String(repeating: "[", count: 20_000),
            String(repeating: "[", count: 10_000) + String(repeating: "]", count: 10_000),
            String(repeating: "(", count: 10_000) + String(repeating: ")", count: 9_999) + " 말",
            String(repeating: "*", count: 20_001),
            String(repeating: "*가", count: 10_000),
            String(repeating: "가 / ", count: 10_000),
            String(repeating: "\\*", count: 10_000),
            "@속도: " + String(repeating: "9", count: 20_000),
            "[쉼 " + String(repeating: "9", count: 20_000) + "." + String(repeating: "9", count: 20_000) + "초]",
            "# " + String(repeating: "#", count: 20_000),
            String(repeating: "\n", count: 20_000),
            String(repeating: "가\n\n", count: 5_000),
        ]
        for text in texts {
            let began = Date()
            let script = parse(text)
            let took = Date().timeIntervalSince(began)
            XCTAssertLessThan(took, 3, "너무 오래 걸린다: \(text.prefix(12))… (\(text.count)자)")
            assertSound(script, String(text.prefix(40)) + "…")
        }
        XCTAssertEqual(parse(texts.last!).cues.count, 5_000)
    }
}
