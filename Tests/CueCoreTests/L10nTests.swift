import XCTest
@testable import CueCore

/// 번역 표와, 여러 언어로 쓴 대본.
final class L10nTests: XCTestCase {
    override func tearDown() { L10n.lang = .ko }

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// 소스 폴더의 줄. 주석은 뗀다.
    private func lines(in folder: String, except skipped: Set<String> = []) throws -> [(file: String, code: String)] {
        let dir = Self.root.appendingPathComponent(folder)
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" && !skipped.contains($0.lastPathComponent) }
        XCTAssertFalse(files.isEmpty)
        return try files.flatMap { file in
            try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").compactMap { line in
                let code = line.replacingOccurrences(of: #"(^|\s)//.*$"#, with: "", options: .regularExpression)
                return code.isEmpty ? nil : (file.lastPathComponent, code)
            }
        }
    }

    private func matches(_ pattern: String, in text: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: pattern)
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map {
            String(text[Range($0.range(at: 1), in: text)!])
        }
    }

    // MARK: 표

    func testEveryTextInTheCodeIsInTheTable() throws {
        let sources = try lines(in: "Sources/CueCard") + lines(in: "Sources/CueCore")
        var used = Set(sources.flatMap { matches(#"\btr\("([^"]*)""#, in: $0.code) })
        used.formUnion(sources.filter { $0.file == "Hotkeys.swift" }.flatMap { matches(#"name: "([^"]*)""#, in: $0.code) })
        XCTAssertGreaterThan(used.count, 80)
        XCTAssertEqual(used.subtracting(L10n.table.keys).sorted(), [], "번역이 없는 문장")
        // 조건식 안의 단추 글처럼 tr( 바로 뒤에 오지 않는 것은 없어야 한다.
        XCTAssertEqual(Set(L10n.table.keys).subtracting(used).sorted(), [], "아무도 쓰지 않는 번역")
    }

    func testNoKoreanTextSkipsTheTable() throws {
        // Snapshot 은 개발용 그림 도구라 보기 글이 한국어다. Preflight 의 두 낱말은 화면이 아니라 점검 기록에 들어간다.
        for (file, code) in try lines(in: "Sources/CueCard", except: ["Snapshot.swift"]) {
            for text in matches(#"(?<!tr\()(?<!name: )"([^"]*[가-힣][^"]*)""#, in: code) where !["모름", "없음", "예시 대본.txt"].contains(text) {
                XCTFail("\(file): tr() 로 감싸지 않은 글: \(text)")
            }
        }
    }

    func testTranslationsAreCompleteAndKeepTheirValues() {
        for (key, row) in L10n.table {
            let wanted = matches("(%[0-9])", in: key).sorted()
            for (lang, text) in [("en", row.en), ("ja", row.ja), ("zh", row.zh)] {
                XCTAssertFalse(text.isEmpty, "\(lang): \(key)")
                XCTAssertEqual(matches("(%[0-9])", in: text).sorted(), wanted, "\(lang): \(key)")
                XCTAssertNil(text.range(of: "[가-힣]", options: .regularExpression), "\(lang) 에 한글이 남았다: \(text)")
            }
        }
    }

    func testValuesAreFilledOnce() {
        L10n.lang = .en
        XCTAssertEqual(tr("파일을 읽지 못했습니다: %1", "100%2.txt"), "Could not read the file: 100%2.txt")
        XCTAssertEqual(tr("%1 (알림 %2개, '대본'에서 볼 수 있습니다)", "a %2", 3), "a %2 (3 notices, see Scripts)")
        L10n.lang = .ko
        XCTAssertEqual(tr("약 %1분 %2초", 1, 20), "약 1분 20초")
        XCTAssertEqual(tr("표에 없는 글"), "표에 없는 글")
    }

    func testPicksTheFirstSupportedLanguage() {
        XCTAssertEqual(Lang.best(for: ["ko-KR", "en-US"]), .ko)
        XCTAssertEqual(Lang.best(for: ["fr-FR", "ja-JP"]), .ja)
        XCTAssertEqual(Lang.best(for: ["zh-Hans-CN"]), .zh)
        XCTAssertEqual(Lang.best(for: ["de-DE"]), .en)
        XCTAssertEqual(Lang.best(for: []), .en)
    }

    // MARK: 다른 말로 쓴 대본

    func testSettingsInEveryLanguage() {
        for text in ["@Title: T\n@speed: 300\n@TARGET: 1 min 30 sec\nHi", "@タイトル: T\n@速度: 300\n@目標: 1分30秒\nはい", "@标题：T\n@速度：300\n@目标：1分钟30秒\n好"] {
            let script = parse(text)
            XCTAssertEqual(script.title, "T")
            XCTAssertEqual(script.charsPerMinute, 300)
            XCTAssertEqual(script.targetSeconds, 90, text)
            XCTAssertEqual(script.warnings, [])
        }
        XCTAssertEqual(parse("@目標: 1時間5分\nはい").targetSeconds, 3900)
        XCTAssertEqual(parse("@目标: 2小时\n好").targetSeconds, 7200)
    }

    func testPauseInEveryLanguage() {
        for text in ["[Pause 2s]", "[pause] 2 sec", "[PAUSE2]", "[Pause for 2 seconds]", "[間 2秒]", "[間2秒]", "[ポーズ] 2秒", "[停顿 2秒]", "[停顿2秒钟]"] {
            XCTAssertEqual(parse(text).cues.first?.lines, [.direction(tag: ScriptParser.pauseTag, text: "", pause: 2)], text)
        }
        XCTAssertEqual(parse("[Pause]").cues.first?.lines, [.direction(tag: ScriptParser.pauseTag, text: "", pause: 1)])
    }

    func testWordsAfterPauseAreNotLost() {
        XCTAssertEqual(parse("[Pause for effect]").cues.first?.lines, [.direction(tag: "Pause", text: "for effect", pause: nil)])
        XCTAssertEqual(parse("[Pause] look at the lens").cues.first?.lines, [.direction(tag: "Pause", text: "look at the lens", pause: nil)])
        XCTAssertEqual(parse("[Paused video]").cues.first?.lines, [.direction(tag: "", text: "Paused video", pause: nil)])
    }

    func testTagsInsideBrackets() {
        XCTAssertEqual(parse("[Screen Open settings]").cues.first?.lines, [.direction(tag: "Screen", text: "Open settings", pause: nil)])
        XCTAssertTrue(ScriptParser.isSceneTag("Scene"))
        XCTAssertTrue(ScriptParser.isSceneTag("장면"))
        XCTAssertFalse(ScriptParser.isSceneTag("Screen"))
    }

    func testSamplesAreEquivalent() throws {
        let scripts = try ["예시 대본.txt", "Sample Script.txt", "サンプル台本.txt", "示例脚本.txt"].map {
            ScriptParser.parse(try Data(contentsOf: Self.root.appendingPathComponent("Examples/" + $0)), fileName: $0)
        }
        let first = scripts[0]
        for script in scripts {
            XCTAssertEqual(script.warnings, [], script.title)
            XCTAssertEqual(script.cues.count, first.cues.count, script.title)
            XCTAssertEqual(script.cues.map(\.pauseSeconds), first.cues.map(\.pauseSeconds), script.title)
            XCTAssertEqual(script.sections.map(\.firstCue), first.sections.map(\.firstCue), script.title)
            XCTAssertEqual(script.targetSeconds, 90, script.title)
        }
    }

    // MARK: 영어의 속도와 길이

    func testEnglishReadsAtASpeakingPace() {
        // 4.5글자 × 150낱말 = 675글자. 속도 280 에서 1분 안팎이어야 한다.
        let cue = parse(Array(repeating: "word words", count: 75).joined(separator: " ")).cues[0]
        XCTAssertEqual(Pacing.seconds(for: cue, cpm: 280), 58, accuracy: 3)
        XCTAssertEqual(Pacing.readingWeight(of: "OBS 를"), 2.8, accuracy: 1e-9)
        XCTAssertEqual(Pacing.readingWeight(of: "Привет"), 2.4, accuracy: 1e-9)
        XCTAssertEqual(Pacing.readingWeight(of: "ㅋㅋㅋ"), 0)
    }

    func testLongCueLimitFollowsTheLanguage() {
        XCTAssertEqual(parse(String(repeating: "a", count: 180)).warnings, [])
        XCTAssertEqual(parse(String(repeating: "a", count: 181)).warnings.count, 1)
        XCTAssertEqual(parse(String(repeating: "가", count: 91)).warnings.count, 1)
        XCTAssertEqual(parse(String(repeating: "あ", count: 91)).warnings.count, 1)
    }

    func testWarningsAreTranslated() {
        L10n.lang = .en
        XCTAssertEqual(parse("@color: red\nHi").warnings, ["Unknown setting: @color"])
    }
}
