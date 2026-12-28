import XCTest
@testable import CueCore

/// 들은 말로 넘기기.
final class VoiceFollowerTests: XCTestCase {
    /// 말을 한 글자씩 늘려 가며 들려주고, 처음 나온 움직임과 그때까지 들은 말을 돌려준다.
    private func listen(_ f: inout VoiceFollower, _ text: String, after said: String = "") -> (move: VoiceFollower.Move, at: String)? {
        for n in 1...text.count {
            let part = said + text.prefix(n)
            if let move = f.hear(part) { return (move, String(text.prefix(n))) }
        }
        return nil
    }
    private func follower(_ script: Script, at index: Int = 0) -> VoiceFollower {
        var f = VoiceFollower(); f.begin(index, in: script); return f
    }

    func testFinishesAtTheLastSyllable() {
        var f = follower(parse("안녕하세요. / 큐카드 연습을 시작합니다."))
        let r = listen(&f, "안녕하세요. 큐카드 연습을 시작합니다.")
        XCTAssertEqual(r?.move, .finished)
        XCTAssertEqual(r?.at, "안녕하세요. 큐카드 연습을 시작합니다")
    }

    func testDoesNotFinishHalfway() {
        var f = follower(parse("오늘은 녹화에 안 찍히는 대본 창을 보여 드릴게요."))
        XCTAssertNil(listen(&f, "오늘은 녹화에 안 찍히는 대본"))
        XCTAssertNil(f.quiet(for: 10), "한참 남았으면 오래 쉬어도 넘기지 않는다")
    }

    func testLateEndingAdvancesWhenTheVoiceStops() {
        // 실제로 인식기는 '보여드릴' 까지만 주고 '게요' 는 다음 말이 나와야 준다.
        var f = follower(parse("오늘은 녹화에 안 찍히는 대본 창을 보여 드릴게요."))
        XCTAssertNil(listen(&f, "오늘은 녹화에 안 찍히는 대본창을 보여드릴"))
        XCTAssertNil(f.quiet(for: 0.3))
        XCTAssertEqual(f.quiet(for: 0.4), .finished)
    }

    func testWaitsLongerAtABreath() {
        var f = follower(parse("오늘은 여기까지 하고 / 끝."))
        XCTAssertNil(listen(&f, "오늘은 여기까지 하고"))
        XCTAssertNil(f.quiet(for: 1.0))
        XCTAssertEqual(f.quiet(for: 1.5), .finished)
    }

    func testMisheardWordsAreForgiven() {
        var f = follower(parse("OBS 33.0.3 버전에서 확인했고, 2026년 12월에 만들었습니다."))
        XCTAssertEqual(listen(&f, "오즈 3303 버전에서 확인했고 2026년 12월에 만들었습니다")?.move, .finished)
    }

    func testAsidesAndRestartsAreForgiven() {
        var f = follower(parse("빈 줄 하나가 큐 하나입니다."))
        XCTAssertEqual(listen(&f, "음 그러니까 빈 줄 하나가 아 다시 할게요 빈 줄 하나가 큐 하나입니다")?.move, .finished)
    }

    func testUnrelatedTalkDoesNotAdvance() {
        var f = follower(parse("대본은 그냥 텍스트 파일입니다.\n\n빈 줄 하나가 큐 하나입니다."))
        XCTAssertNil(listen(&f, "잠깐만요 전화가 와서 받고 오겠습니다 이따가 다시 하죠 물 좀 마시고 올게요 네 그럼요 괜찮습니다"))
        XCTAssertNil(f.quiet(for: 30))
    }

    func testFollowsTheNextCueWhenTheEndIsChanged() {
        let script = parse("대본은 그냥 텍스트 파일입니다.\n\n빈 줄 하나가 큐 하나입니다.\n\n마지막 큐입니다.")
        var f = follower(script)
        let r = listen(&f, "대본은 별거 아니고요 빈 줄 하나가 큐 하나입니다")
        XCTAssertEqual(r?.move, .jump(1))
        // 첫마디로 쓴 말은 새 큐의 것이다. 이어서 읽으면 그대로 끝난다.
        f.begin(1, in: script)
        XCTAssertEqual(f.hear("대본은 별거 아니고요 빈 줄 하나가 큐 하나입니다"), .finished)
    }

    func testDirectionCueIsFollowedByTheNextWords() {
        let script = parse("설정 창을 열겠습니다.\n\n[화면] 설정 창 열기\n\n이 단추를 누르면 됩니다.")
        var f = follower(script)
        let first = "설정 창을 열겠습니다"
        XCTAssertEqual(listen(&f, first)?.move, .finished)
        f.begin(1, in: script)
        XCTAssertTrue(f.finished, "읽을 말이 없으면 기다리기만 한다")
        XCTAssertNil(f.quiet(for: 60))
        XCTAssertEqual(listen(&f, " 이 단추를 누르면 됩니다", after: first)?.move, .jump(2))
    }

    func testWordsOfTheLastCueAreNotCountedAgain() {
        let script = parse("정말 좋습니다.\n\n정말 좋습니다.\n\n끝났습니다 여러분.")
        var f = follower(script)
        XCTAssertEqual(f.hear("정말 좋습니다"), .finished)
        f.begin(1, in: script)
        XCTAssertNil(f.hear("정말 좋습니다."))
        XCTAssertNil(f.quiet(for: 5))
        XCTAssertEqual(f.hear("정말 좋습니다. 정말 좋습니다."), .finished)
    }

    func testManualStepForgetsWhatWasSaid() {
        let script = parse("첫째 줄을 읽습니다.\n\n둘째 문장은 다릅니다.")
        var f = follower(script)
        XCTAssertNil(f.hear("첫째 줄"))
        f.begin(1, in: script)
        XCTAssertNil(f.quiet(for: 5), "새 큐에서는 아직 아무 말도 안 했다")
        XCTAssertEqual(f.hear("첫째 줄 둘째 문장은 다릅니다"), .finished)
    }

    func testShortCueNeedsOnlySpeechAndSilence() {
        var f = follower(parse("네."))
        XCTAssertNil(f.quiet(for: 5), "말이 없으면 넘기지 않는다")
        XCTAssertNil(f.hear("응"))
        XCTAssertNil(f.quiet(for: 0.5))
        XCTAssertEqual(f.quiet(for: 0.6), .finished)
    }

    func testEnglish() {
        let script = parse("Hello. / Today I will show you *one new thing*.\n\nThis is the button to press.")
        var f = follower(script)
        XCTAssertNil(listen(&f, "Hello today I will show you"))
        XCTAssertNil(f.quiet(for: 3))
        XCTAssertEqual(listen(&f, " one new thing", after: "Hello today I will show you")?.move, .finished)
        f.begin(1, in: script)
        XCTAssertEqual(f.hear("Hello today I will show you one new thing. This is the bottom to press"), .finished)
    }

    func testJapaneseAndChinese() {
        var ja = follower(parse("こんにちは。 / CueCard の練習を始めます。"))
        XCTAssertEqual(listen(&ja, "こんにちはキューカードの練習を始めます")?.move, .finished)
        var zh = follower(parse("大家好。 / 现在开始练习使用 CueCard。"))
        XCTAssertNil(listen(&zh, "大家好现在开始"))
        XCTAssertNil(listen(&zh, "练习使用", after: "大家好现在开始"))
        XCTAssertEqual(zh.quiet(for: 0.4), .finished)
    }

    func testRevisedAndShrinkingTextIsSafe() {
        let script = parse("첫째 줄을 읽습니다.\n\n둘째 줄을 읽습니다.")
        var f = follower(script)
        XCTAssertEqual(f.hear("첫째 줄을 읽습니다"), .finished)
        f.begin(1, in: script)
        XCTAssertNil(f.hear("첫째"))
        XCTAssertNil(f.hear(""))
        XCTAssertNil(f.quiet(for: 9))
        f.clearHeard()
        XCTAssertEqual(f.hear("둘째 줄을 읽습니다"), .finished)
    }

    func testHourLongTalkIsTrimmedWithoutLosingThePlace() {
        let script = parse("첫째 줄을 읽습니다.\n\n둘째 문장은 다릅니다.")
        var f = follower(script)
        for _ in 0..<300 { f.settle("전혀 다른 이야기를 길게 합니다"); XCTAssertNil(f.hear("")) }
        XCTAssertNil(f.hear("첫째 줄을"))
        f.settle("첫째 줄을 읽습니다")
        XCTAssertEqual(f.hear(""), .finished)
        f.begin(1, in: script)
        for _ in 0..<300 { f.settle("전혀 다른 이야기를 길게 합니다"); XCTAssertNil(f.hear("")) }
        XCTAssertEqual(f.hear("둘째 문장은 다릅니다"), .finished)
    }

    func testGateTellsSpeechFromRoomNoise() {
        var gate = VoiceGate()
        for _ in 0..<20 { _ = gate.add(level: -48, seconds: 0.1) }
        XCTAssertEqual(gate.add(level: -20, seconds: 0.1), 0)
        for _ in 0..<100 { XCTAssertEqual(gate.add(level: -22, seconds: 0.1), 0, "길게 말해도 소음으로 여기지 않는다") }
        XCTAssertEqual(gate.add(level: -47, seconds: 0.1), 0.1, accuracy: 1e-9)
        XCTAssertEqual(gate.add(level: -47, seconds: 0.1), 0.2, accuracy: 1e-9)
    }

    func testEmptyScriptAndEndCard() {
        var f = follower(.empty)
        XCTAssertNil(f.hear("아무 말"))
        f.begin(5, in: parse("하나"))
        XCTAssertNil(f.hear("아무 말 하나"))
        XCTAssertNil(f.quiet(for: 9))
    }

    func testLongTalkStaysFast() {
        var f = follower(parse(String(repeating: "가나다라마바사 ", count: 25)))
        let talk = String(repeating: "전혀 다른 이야기를 길게 합니다 ", count: 400)
        let start = Date()
        for n in 0..<50 { XCTAssertNil(f.hear(talk + String(repeating: "아", count: n))) }
        XCTAssertLessThan(Date().timeIntervalSince(start), 2.5)
    }
}
