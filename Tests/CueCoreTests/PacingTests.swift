import XCTest
@testable import CueCore

/// 읽는 시간 어림.
final class PacingTests: XCTestCase {
    private func cue(_ text: String) -> Cue {
        let script = parse(text)
        XCTAssertEqual(script.cues.count, 1, "큐 하나짜리 글이어야 한다")
        return script.cues[0]
    }

    // MARK: 글자 무게

    func testHangulSyllableWeighsOne() {
        XCTAssertEqual(Pacing.weight(of: "안녕하세요"), 5, accuracy: 1e-9)
        XCTAssertEqual(Pacing.weight(of: "가"), 1, accuracy: 1e-9)
        XCTAssertEqual(Pacing.weight(of: "힣"), 1, accuracy: 1e-9)
    }

    func testIdeographsAndKanaWeighOne() {
        XCTAssertEqual(Pacing.weight(of: "漢字"), 2, accuracy: 1e-9)
        XCTAssertEqual(Pacing.weight(of: "ひらがな"), 4, accuracy: 1e-9)
        XCTAssertEqual(Pacing.weight(of: "カタカナ"), 4, accuracy: 1e-9)
        XCTAssertEqual(Pacing.weight(of: "東京タワーへ"), 6, accuracy: 1e-9)
    }

    func testDigitWeighsOneAndAHalf() {
        XCTAssertEqual(Pacing.weight(of: "7"), 1.5, accuracy: 1e-9)
        XCTAssertEqual(Pacing.weight(of: "2026"), 6, accuracy: 1e-9)
        XCTAssertEqual(Pacing.weight(of: "２４"), 3, accuracy: 1e-9)
    }

    func testLatinLetterWeighsPointSix() {
        XCTAssertEqual(Pacing.weight(of: "a"), 0.6, accuracy: 1e-9)
        XCTAssertEqual(Pacing.weight(of: "OBS"), 1.8, accuracy: 1e-9)
        XCTAssertEqual(Pacing.weight(of: "café"), 2.4, accuracy: 1e-9)
        XCTAssertEqual(Pacing.weight(of: "ＡＢ"), 1.2, accuracy: 1e-9)
    }

    func testEverythingElseWeighsNothing() {
        XCTAssertEqual(Pacing.weight(of: ""), 0)
        XCTAssertEqual(Pacing.weight(of: " \t\u{3000}\n"), 0)
        XCTAssertEqual(Pacing.weight(of: ".,!?…·-—()[]*/#@\"'"), 0)
        XCTAssertEqual(Pacing.weight(of: "😀👍"), 0)
        XCTAssertEqual(Pacing.weight(of: "×÷+="), 0)
        XCTAssertEqual(Pacing.weight(of: "ㅋㅋㅋ"), 0, "낱자만 쓴 것은 읽는 글자로 세지 않는다")
    }

    func testMixedText() {
        // 한글 6 + 숫자 2×1.5 + 영문 3×0.6
        XCTAssertEqual(Pacing.weight(of: "OBS 33 버전을 씁니다."), 6 + 3 + 1.8, accuracy: 1e-9)
    }

    func testDecomposedHangulWeighsTheSame() {
        let loose = "안녕하세요".decomposedStringWithCanonicalMapping
        XCTAssertGreaterThan(loose.unicodeScalars.count, 5)
        XCTAssertEqual(Pacing.weight(of: loose), 5, accuracy: 1e-9)
    }

    // MARK: 큐 하나의 시간

    func testSpokenCueUsesWeightAndSpeed() {
        let text = String(repeating: "가", count: 70)
        XCTAssertEqual(Pacing.seconds(for: cue(text), cpm: 280), 15, accuracy: 1e-9)
        XCTAssertEqual(Pacing.seconds(for: cue(text), cpm: 420), 10, accuracy: 1e-9)
        XCTAssertEqual(Pacing.seconds(for: cue(text), cpm: 210), 20, accuracy: 1e-9)
    }

    func testShortSpokenCueTakesAtLeastOneAndAHalfSeconds() {
        XCTAssertEqual(Pacing.seconds(for: cue("네."), cpm: 280), 1.5, accuracy: 1e-9)
        XCTAssertEqual(Pacing.seconds(for: cue("…"), cpm: 280), 1.5, accuracy: 1e-9)
        // 7자: 7 ÷ 280 × 60 = 1.5
        XCTAssertEqual(Pacing.seconds(for: cue("가나다라마바사"), cpm: 280), 1.5, accuracy: 1e-9)
        XCTAssertEqual(Pacing.seconds(for: cue("가나다라마바사아자차카타파하"), cpm: 280), 3, accuracy: 1e-9)
    }

    func testSpokenCueAddsPause() {
        let text = String(repeating: "가", count: 70)
        XCTAssertEqual(Pacing.seconds(for: cue(text + "\n[쉼 2초]"), cpm: 280), 17, accuracy: 1e-9)
        XCTAssertEqual(Pacing.seconds(for: cue("네.\n[쉼 2초]\n[쉼] 1.5초"), cpm: 280), 5, accuracy: 1e-9)
    }

    func testAllSpokenLinesOfCueCount() {
        let line = String(repeating: "가", count: 35)
        XCTAssertEqual(Pacing.seconds(for: cue("\(line)\n\(line)"), cpm: 280), 15, accuracy: 1e-9)
    }

    func testEmphasisAndBreathDoNotChangeWeight() {
        XCTAssertEqual(Pacing.seconds(for: cue("오늘은 *절반*으로 / 줄여요. 정말 많이 줄여요."), cpm: 60),
                       Pacing.seconds(for: cue("오늘은 절반으로 줄여요. 정말 많이 줄여요."), cpm: 60), accuracy: 1e-9)
    }

    func testPauseOnlyCueTakesItsPause() {
        XCTAssertEqual(Pacing.seconds(for: cue("[쉼 2초]"), cpm: 280), 2, accuracy: 1e-9)
        XCTAssertEqual(Pacing.seconds(for: cue("[쉼]"), cpm: 280), 1, accuracy: 1e-9)
        XCTAssertEqual(Pacing.seconds(for: cue("[쉼 2초]\n[쉼 3초]"), cpm: 280), 5, accuracy: 1e-9)
        XCTAssertEqual(Pacing.seconds(for: cue("[화면] 창 열기\n[쉼 2초]"), cpm: 280), 2, accuracy: 1e-9)
    }

    func testDirectionOnlyCueTakesNoTime() {
        XCTAssertEqual(Pacing.seconds(for: cue("[화면] 설정 창 열기"), cpm: 280), 0)
        XCTAssertEqual(Pacing.seconds(for: cue("[카메라 보고 인사]\n[물 마시기]"), cpm: 280), 0)
        XCTAssertEqual(Pacing.seconds(for: cue("(웃으며)"), cpm: 280), 0)
    }

    func testDirectionTextAndNotesAreNotRead() {
        XCTAssertEqual(Pacing.seconds(for: cue("[화면] 아주 아주 아주 아주 아주 긴 지시를 여기에 적어 둔다\n(아주 아주 긴 메모) 네."), cpm: 280), 1.5, accuracy: 1e-9)
    }

    func testOddSpeedsDoNotBreak() {
        let text = String(repeating: "가", count: 70)
        for cpm in [0, -100, 1, Int.max] {
            let seconds = Pacing.seconds(for: cue(text), cpm: cpm)
            XCTAssertTrue(seconds.isFinite && seconds >= 1.5, "\(cpm): \(seconds)")
        }
        XCTAssertEqual(Pacing.seconds(for: cue(text), cpm: 0), 70 * 60, accuracy: 1e-6, "0 은 1 로 본다")
    }

    // MARK: 남은 시간

    private let sample = [
        String(repeating: "가", count: 70),          // 15초
        "[화면] 설정 창 열기",                          // 지시만: 3초
        "[쉼 2초]",                                    // 2초
        "네.\n[쉼 4초]",                               // 1.5 + 4
        "(웃으며)",                                    // 말도 쉼도 없음: 3초
        String(repeating: "나", count: 140),          // 30초
    ].joined(separator: "\n\n")

    func testEstimateSumsCuesAndCountsDirectionOnlyAsThreeSeconds() {
        let script = parse(sample)
        XCTAssertEqual(script.cues.count, 6)
        XCTAssertEqual(Pacing.estimate(script, cpm: 280), 15 + 3 + 2 + 5.5 + 3 + 30, accuracy: 1e-9)
    }

    func testEstimateFromIndex() {
        let script = parse(sample)
        XCTAssertEqual(Pacing.estimate(script, cpm: 280, from: 0), 58.5, accuracy: 1e-9)
        XCTAssertEqual(Pacing.estimate(script, cpm: 280, from: 1), 43.5, accuracy: 1e-9)
        XCTAssertEqual(Pacing.estimate(script, cpm: 280, from: 2), 40.5, accuracy: 1e-9)
        XCTAssertEqual(Pacing.estimate(script, cpm: 280, from: 5), 30, accuracy: 1e-9)
        XCTAssertEqual(Pacing.estimate(script, cpm: 280, from: 6), 0, "끝 카드에서는 남은 것이 없다")
        XCTAssertEqual(Pacing.estimate(script, cpm: 280, from: 99), 0)
        XCTAssertEqual(Pacing.estimate(script, cpm: 280, from: -4), 58.5, accuracy: 1e-9)
    }

    func testEstimateOfEmptyScriptIsZero() {
        XCTAssertEqual(Pacing.estimate(Script.empty, cpm: 280), 0)
        XCTAssertEqual(Pacing.estimate(parse("# 섹션만"), cpm: 280, from: 0), 0)
    }

    func testEstimateGetsShorterWhenReadingFaster() {
        let script = parse(sample)
        XCTAssertLessThan(Pacing.estimate(script, cpm: 400), Pacing.estimate(script, cpm: 280))
        XCTAssertLessThan(Pacing.estimate(script, cpm: 280), Pacing.estimate(script, cpm: 180))
    }

    func testZeroSecondPauseCueIsNotCountedAsDirectionOnly() {
        // 쉼 지시가 있으면 0초여도 쉼 큐다.
        XCTAssertEqual(Pacing.estimate(parse("[쉼 0]"), cpm: 280), 0)
    }
}
