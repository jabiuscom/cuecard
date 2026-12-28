import XCTest
@testable import CueCore

/// 규칙 1: 글자 풀기, 줄바꿈, 앞뒤 빈칸.
final class ParserDecodeTests: XCTestCase {
    private let cp949 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(0x0422))

    // MARK: UTF-8

    func testUTF8() {
        let script = ScriptParser.parse(Data("안녕하세요.\n\n[화면] 설정 창 열기".utf8), fileName: "대본.txt")
        XCTAssertEqual(script.cues.map(\.lines), [[say("안녕하세요.")], [direct("화면", "설정 창 열기")]])
        XCTAssertEqual(script.title, "대본")
        XCTAssertEqual(script.warnings, [])
    }

    func testUTF8BOMIsStripped() {
        let data = Data([0xEF, 0xBB, 0xBF]) + Data("@제목: 표시 있는 파일\n# 처음\n안녕".utf8)
        let script = ScriptParser.parse(data, fileName: "대본.txt")
        XCTAssertEqual(script.title, "표시 있는 파일")
        XCTAssertEqual(script.sections, [Section(title: "처음", firstCue: 0)])
        XCTAssertEqual(script.cues.map(\.lines), [[say("안녕")]])
    }

    func testBOMCharacterInTextIsStripped() {
        let script = parse("\u{FEFF}# 처음\n안녕")
        XCTAssertEqual(script.sections.map(\.title), ["처음"])
        XCTAssertEqual(script.cues.map(\.lines), [[say("안녕")]])
    }

    func testEmptyData() {
        let script = ScriptParser.parse(Data(), fileName: "빈 파일.txt")
        XCTAssertEqual(script.title, "빈 파일")
        XCTAssertTrue(script.cues.isEmpty)
        XCTAssertEqual(script.warnings, ["읽을 큐가 없습니다."])
    }

    // MARK: CP949

    func testCP949() {
        // "안녕하세요" 를 윈도우 메모장이 ANSI 로 저장한 바이트.
        let bytes: [UInt8] = [0xBE, 0xC8, 0xB3, 0xE7, 0xC7, 0xCF, 0xBC, 0xBC, 0xBF, 0xE4]
        XCTAssertNil(String(data: Data(bytes), encoding: .utf8), "이 바이트는 UTF-8 이 아니어야 한다")
        XCTAssertEqual("안녕하세요".data(using: cp949), Data(bytes))
        XCTAssertEqual(ScriptParser.decode(Data(bytes)), "안녕하세요")
        let script = ScriptParser.parse(Data(bytes), fileName: "메모장.txt")
        XCTAssertEqual(script.cues.map(\.lines), [[say("안녕하세요")]])
        XCTAssertEqual(script.warnings, [])
    }

    func testCP949WholeScript() throws {
        // 똠, 펲 은 옛 EUC-KR 에는 없고 CP949 에만 있는 글자다.
        let text = "@제목: 똠방각하\r\n# 오프닝\r\n펲시 한 잔 하시죠.\r\n[화면] 설정 창 열기\r\n\r\n(웃으며) 저도 그랬어요.\r\n"
        let data = try XCTUnwrap(text.data(using: cp949))
        XCTAssertNil(String(data: data, encoding: .utf8))
        let script = ScriptParser.parse(data, fileName: "메모장.txt")
        XCTAssertEqual(script.title, "똠방각하")
        XCTAssertEqual(script.sections, [Section(title: "오프닝", firstCue: 0)])
        XCTAssertEqual(script.cues.map(\.lines), [
            [say("펲시 한 잔 하시죠."), direct("화면", "설정 창 열기")],
            [.note("웃으며"), say("저도 그랬어요.")],
        ])
        XCTAssertEqual(script.warnings, [])
    }

    // MARK: UTF-16

    private let utf16Sample = "안녕 하세요\n[화면] abc 열기"
    private var utf16Expected: [[Line]] { [[say("안녕 하세요"), direct("화면", "abc 열기")]] }

    func testUTF16LittleEndianWithBOM() throws {
        let data = Data([0xFF, 0xFE]) + (try XCTUnwrap(utf16Sample.data(using: .utf16LittleEndian)))
        XCTAssertEqual(ScriptParser.decode(data), utf16Sample)
        XCTAssertEqual(ScriptParser.parse(data, fileName: "a.txt").cues.map(\.lines), utf16Expected)
    }

    func testUTF16BigEndianWithBOM() throws {
        let data = Data([0xFE, 0xFF]) + (try XCTUnwrap(utf16Sample.data(using: .utf16BigEndian)))
        XCTAssertEqual(ScriptParser.decode(data), utf16Sample)
        XCTAssertEqual(ScriptParser.parse(data, fileName: "a.txt").cues.map(\.lines), utf16Expected)
    }

    func testUTF16WithoutBOM() throws {
        // 표시가 없어도 빈칸과 줄바꿈의 0 바이트 자리로 바이트 순서를 안다.
        let little = try XCTUnwrap(utf16Sample.data(using: .utf16LittleEndian))
        let big = try XCTUnwrap(utf16Sample.data(using: .utf16BigEndian))
        XCTAssertEqual(ScriptParser.decode(little), utf16Sample)
        XCTAssertEqual(ScriptParser.decode(big), utf16Sample)
        XCTAssertEqual(ScriptParser.parse(little, fileName: "a.txt").cues.map(\.lines), utf16Expected)
    }

    func testUTF16WithBOMAndNoText() {
        let script = ScriptParser.parse(Data([0xFF, 0xFE]), fileName: "빈.txt")
        XCTAssertEqual(script.warnings, ["읽을 큐가 없습니다."])
    }

    // MARK: 못 읽는 파일

    func testUnreadableDataGivesEmptyScriptWithOneWarning() {
        for bytes: [UInt8] in [[0xFF, 0xFF, 0xFF], [0xFF], [0x80], [0xC8], [0xFF, 0xFE, 0x00, 0xD8], [0x81, 0x20, 0x81, 0x20]] {
            XCTAssertNil(ScriptParser.decode(Data(bytes)), "\(bytes)")
            let script = ScriptParser.parse(Data(bytes), fileName: "깨진 파일.txt")
            XCTAssertEqual(script.title, "깨진 파일", "\(bytes)")
            XCTAssertTrue(script.cues.isEmpty)
            XCTAssertTrue(script.sections.isEmpty)
            XCTAssertNil(script.charsPerMinute)
            XCTAssertNil(script.targetSeconds)
            XCTAssertEqual(script.warnings.count, 1, "\(bytes)")
            XCTAssertNotEqual(script.warnings.first, "읽을 큐가 없습니다.")
        }
    }

    // MARK: 줄바꿈

    func testCRLF() {
        let script = parse("가\r\n나\r\n\r\n다\r\n")
        XCTAssertEqual(script.cues.map(\.lines), [[say("가"), say("나")], [say("다")]])
    }

    func testCROnly() {
        let script = parse("가\r나\r\r다\r")
        XCTAssertEqual(script.cues.map(\.lines), [[say("가"), say("나")], [say("다")]])
    }

    func testMixedLineEndings() {
        let script = parse("가\r\n나\n다\r\r\n라\n\r\n마")
        XCTAssertEqual(script.cues.map(\.lines), [[say("가"), say("나"), say("다")], [say("라")], [say("마")]])
    }

    func testCRLFIsNotTwoBreaks() {
        // CRLF 를 줄바꿈 둘로 세면 줄마다 큐가 갈린다.
        XCTAssertEqual(parse("가\r\n나").cues.count, 1)
    }

    func testOtherLineSeparators() {
        XCTAssertEqual(parse("가\u{2028}나\u{2029}\u{2029}다").cues.map(\.lines), [[say("가"), say("나")], [say("다")]])
    }

    // MARK: 빈칸

    func testLinesAreTrimmed() {
        XCTAssertEqual(allLines("   안녕하세요.  "), [say("안녕하세요.")])
        XCTAssertEqual(allLines("\t안녕하세요.\t"), [say("안녕하세요.")])
        XCTAssertEqual(allLines("\u{3000}안녕하세요.\u{3000}"), [say("안녕하세요.")])
        XCTAssertEqual(allLines("\u{00A0}안녕하세요.\u{00A0}"), [say("안녕하세요.")])
        XCTAssertEqual(allLines(" \u{3000}\u{00A0}\t[화면] 열기 \u{00A0}\u{3000}"), [direct("화면", "열기")])
    }

    func testInnerSpacingIsKept() {
        XCTAssertEqual(allLines("하나  둘\u{3000}셋"), [say("하나  둘\u{3000}셋")])
    }

    func testWhitespaceOnlyLineIsBlank() {
        for blank in [" ", "\t", "\u{3000}", "\u{00A0}", " \u{3000}\u{00A0}\t "] {
            XCTAssertEqual(parse("가\n\(blank)\n나").cues.count, 2, "빈칸 줄: \(blank.unicodeScalars.map { $0.value })")
        }
    }

    func testSeveralBlankLinesAreOneBoundary() {
        XCTAssertEqual(parse("\n\n가\n\n\n \n\n나\n\n\n").cues.map(\.lines), [[say("가")], [say("나")]])
    }

    func testNullCharactersAreDropped() {
        XCTAssertEqual(allLines("가\u{0}나"), [say("가나")])
        XCTAssertEqual(ScriptParser.parse(Data([0x41, 0x00, 0x42]), fileName: "a.txt").cues.map(\.lines), [[say("AB")]])
    }

    func testDecomposedHangulIsComposed() {
        // 맥 파일 이름에서 복사한 글처럼 자모가 풀려 있어도 같은 대본이 된다.
        let loose = "[화면] 설정 창 열기".decomposedStringWithCanonicalMapping
        XCTAssertGreaterThan(loose.unicodeScalars.count, "[화면] 설정 창 열기".unicodeScalars.count)
        let lines = allLines(loose)
        XCTAssertEqual(lines, [direct("화면", "설정 창 열기")])
        guard case .direction(let tag, _, _)? = lines.first else { return XCTFail("지시가 아니다") }
        XCTAssertEqual(Array(tag.unicodeScalars), Array("화면".unicodeScalars))
    }
}
