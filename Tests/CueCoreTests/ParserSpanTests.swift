import XCTest
@testable import CueCore

/// 규칙 5: 읽을 말 안의 강조와 숨표.
final class ParserSpanTests: XCTestCase {

    // MARK: 강조

    func testEmphasisInMiddle() {
        XCTAssertEqual(spans("오늘은 *절반*으로 줄여요."), [plain("오늘은 "), strong("절반"), plain("으로 줄여요.")])
    }

    func testEmphasisAtStartAndEnd() {
        XCTAssertEqual(spans("*처음*부터"), [strong("처음"), plain("부터")])
        XCTAssertEqual(spans("끝까지 *강조*"), [plain("끝까지 "), strong("강조")])
        XCTAssertEqual(spans("*전부*"), [strong("전부")])
    }

    func testSeveralEmphases() {
        XCTAssertEqual(spans("*하나* 그리고 *둘*"), [strong("하나"), plain(" 그리고 "), strong("둘")])
        XCTAssertEqual(spans("*하나**둘*"), [strong("하나"), plain("둘*")])
    }

    func testEmphasisKeepsInnerSpacing() {
        XCTAssertEqual(spans("이건 *아주  중요한 말* 입니다"), [plain("이건 "), strong("아주  중요한 말"), plain(" 입니다")])
    }

    func testUnmatchedStarIsLiteral() {
        XCTAssertEqual(spans("별 * 하나"), [plain("별 * 하나")])
        XCTAssertEqual(spans("*"), [plain("*")])
        XCTAssertEqual(spans("세 *개*의 별*"), [plain("세 "), strong("개"), plain("의 별*")])
        XCTAssertEqual(spans("5 * 3 은 15"), [plain("5 * 3 은 15")])
    }

    func testEmptyEmphasisIsLiteral() {
        XCTAssertEqual(spans("별 ** 둘"), [plain("별 ** 둘")])
        XCTAssertEqual(spans("**"), [plain("**")])
        XCTAssertEqual(spans("별 * * 사이가 빈칸"), [plain("별 * * 사이가 빈칸")])
    }

    func testDoubleStarsWorkLikeSingle() {
        // 마크다운처럼 ** 로 감싸도 강조다.
        XCTAssertEqual(spans("이건 **굵게** 읽기"), [plain("이건 "), strong("굵게"), plain(" 읽기")])
    }

    func testStarsOnDifferentLinesDoNotPair() {
        XCTAssertEqual(allLines("*첫 줄에서 열고\n둘째 줄에서 닫기*"), [say("*첫 줄에서 열고"), say("둘째 줄에서 닫기*")])
    }

    // MARK: 숨표

    func testBreathInMiddle() {
        XCTAssertEqual(spans("오늘은 / 줄여요."), [plain("오늘은 "), breath, plain(" 줄여요.")])
    }

    func testBreathAtLineEnd() {
        XCTAssertEqual(spans("여기서 숨 /"), [plain("여기서 숨 "), breath])
    }

    func testSeveralBreaths() {
        XCTAssertEqual(spans("하나 / 둘 / 셋"), [plain("하나 "), breath, plain(" 둘 "), breath, plain(" 셋")])
        XCTAssertEqual(spans("하나 / 둘 /"), [plain("하나 "), breath, plain(" 둘 "), breath])
    }

    func testBreathKeepsOneSpaceOnEachSide() {
        XCTAssertEqual(spans("하나   /   둘"), [plain("하나 "), breath, plain(" 둘")])
        XCTAssertEqual(spans("하나\u{3000}/\u{00A0}둘"), [plain("하나 "), breath, plain(" 둘")])
        XCTAssertEqual(spans("하나 \t /"), [plain("하나 "), breath])
    }

    func testOtherSlashesAreLiteral() {
        for text in ["24/7 열려 있어요", "TCP/IP 설정", "가 // 나", "가 /나", "가/ 나", "/ 로 시작", "/", "http://example.com 을 여세요"] {
            XCTAssertEqual(spans(text), [plain(text)], text)
        }
        // 분수의 빗금은 글자, 빈칸 사이의 빗금만 숨표.
        XCTAssertEqual(spans("1/2 / 3/4"), [plain("1/2 "), breath, plain(" 3/4")])
    }

    func testBreathBesideEmphasis() {
        XCTAssertEqual(spans("오늘은 *절반*으로 / 줄여요."), [plain("오늘은 "), strong("절반"), plain("으로 "), breath, plain(" 줄여요.")])
        XCTAssertEqual(spans("*절반* / 으로"), [strong("절반"), plain(" "), breath, plain(" 으로")])
        XCTAssertEqual(spans("줄여요 / *절반*"), [plain("줄여요 "), breath, plain(" "), strong("절반")])
    }

    func testBreathInsideEmphasis() {
        XCTAssertEqual(spans("*하나 / 둘*"), [strong("하나 "), breath, strong(" 둘")])
    }

    // MARK: 조각의 성질

    func testJoinedTextIsTheVisibleSentence() {
        // 별과 숨표 빗금만 빠지고 나머지 글자는 그대로다.
        let script = parse("오늘은 *절반*으로 / 줄여요.")
        XCTAssertEqual(script.cues[0].spokenText, "오늘은 절반으로  줄여요.")
        XCTAssertEqual(parse("값은 24/7, TCP/IP, *셋* 입니다").cues[0].spokenText, "값은 24/7, TCP/IP, 셋 입니다")
    }

    func testBreathSpanHasNoText() {
        for span in spans("하나 / 둘 / *셋* /") where span.kind == .breath {
            XCTAssertEqual(span.text, "")
        }
    }

    func testNoEmptyOrRepeatedSpans() {
        for text in ["*가*", "가 / 나", "*가* / *나*", "가*나*다 / 라", "* / *", "** / **", "*가 /*", "가 / / 나"] {
            let result = spans(text)
            XCTAssertFalse(result.isEmpty, text)
            for (i, span) in result.enumerated() {
                if span.kind == .breath { continue }
                XCTAssertFalse(span.text.isEmpty, "빈 조각: \(text)")
                if i > 0 { XCTAssertNotEqual(result[i - 1].kind, span.kind, "같은 종류가 이어진다: \(text)") }
            }
        }
    }

    func testEmojiStarIsNotAMarker() {
        // 글자 하나로 묶인 그림 글자(별표 키캡)는 표시가 아니다.
        let keycap = "*\u{FE0F}\u{20E3}"
        XCTAssertEqual(spans("\(keycap)가\(keycap)"), [plain("\(keycap)가\(keycap)")])
    }
}
