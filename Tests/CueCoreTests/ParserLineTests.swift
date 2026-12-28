import XCTest
@testable import CueCore

/// 규칙 2, 3, 4: 전각 표시, 역빗금, 줄의 종류.
final class ParserLineTests: XCTestCase {

    // MARK: 읽을 말

    func testPlainLineIsSpoken() {
        XCTAssertEqual(allLines("안녕하세요."), [say("안녕하세요.")])
    }

    func testOneWrittenLineIsOneSpokenLine() {
        XCTAssertEqual(allLines("첫 줄\n둘째 줄\n셋째 줄"), [say("첫 줄"), say("둘째 줄"), say("셋째 줄")])
    }

    // MARK: 주석

    func testCommentIsIgnored() {
        let script = parse("// 틀리면 여기만 다시")
        XCTAssertTrue(script.cues.isEmpty)
        XCTAssertEqual(script.warnings, ["읽을 큐가 없습니다."])
    }

    func testCommentVariants() {
        XCTAssertEqual(allLines("//\n//붙여 쓴 주석\n/// 빗금 셋\n가"), [say("가")])
    }

    func testCommentDoesNotSplitCue() {
        XCTAssertEqual(parse("가\n// 주석\n나").cues.map(\.lines), [[say("가"), say("나")]])
    }

    func testCommentOnlyRunMakesNoCue() {
        XCTAssertEqual(parse("가\n\n// 주석 하나\n// 주석 둘\n\n나").cues.map(\.lines), [[say("가")], [say("나")]])
    }

    func testSlashesInsideLineAreNotComment() {
        XCTAssertEqual(allLines("주소는 http://example.com 입니다 // 이건 주석 아님"), [say("주소는 http://example.com 입니다 // 이건 주석 아님")])
        XCTAssertEqual(allLines("/ 하나로 시작"), [say("/ 하나로 시작")])
    }

    // MARK: 설정 (@)

    func testTitle() {
        XCTAssertEqual(parse("@제목: 듀오컷 소개 영상\n가").title, "듀오컷 소개 영상")
        XCTAssertEqual(parse("@제목:붙여 쓴 제목\n가").title, "붙여 쓴 제목")
        XCTAssertEqual(parse("@제목 : 띄어 쓴 제목\n가").title, "띄어 쓴 제목")
        XCTAssertEqual(parse("@제목: 시간: 3시\n가").title, "시간: 3시")
    }

    func testTitleFallsBackToFileName() {
        XCTAssertEqual(parse("가", file: "소개 영상.txt").title, "소개 영상")
        XCTAssertEqual(parse("가", file: "소개.영상.md").title, "소개.영상")
        XCTAssertEqual(parse("가", file: "/Users/someone/Movies/CueCard/예시 대본.txt").title, "예시 대본")
        XCTAssertEqual(parse("가", file: "확장자 없음").title, "확장자 없음")
        XCTAssertEqual(parse("가", file: "3.1절 대본").title, "3.1절 대본")
        XCTAssertEqual(parse("가", file: ".숨김").title, ".숨김")
        XCTAssertEqual(parse("가", file: "").title, "")
        XCTAssertEqual(parse("@제목:\n가", file: "파일 이름.txt").title, "파일 이름")
    }

    func testSpeed() {
        XCTAssertEqual(parse("@속도: 290\n가").charsPerMinute, 290)
        XCTAssertEqual(parse("@속도:300\n가").charsPerMinute, 300)
        XCTAssertEqual(parse("@속도: 분당 310자\n가").charsPerMinute, 310)
        XCTAssertEqual(parse("@속도: ２９０\n가").charsPerMinute, 290)
        XCTAssertNil(parse("가").charsPerMinute)
    }

    func testSpeedIsClamped() {
        XCTAssertEqual(parse("@속도: 100\n가").charsPerMinute, 180)
        XCTAssertEqual(parse("@속도: 0\n가").charsPerMinute, 180)
        XCTAssertEqual(parse("@속도: 180\n가").charsPerMinute, 180)
        XCTAssertEqual(parse("@속도: 400\n가").charsPerMinute, 400)
        XCTAssertEqual(parse("@속도: 401\n가").charsPerMinute, 400)
        XCTAssertEqual(parse("@속도: 99999999999999999999999999999999999999\n가").charsPerMinute, 400)
    }

    func testUnreadableSpeedIsIgnoredWithWarning() {
        let script = parse("@속도: 300\n@속도: 빠르게\n가")
        XCTAssertEqual(script.charsPerMinute, 300)
        XCTAssertEqual(script.warnings, ["@속도 값을 읽지 못했습니다: 빠르게"])
    }

    func testTarget() {
        XCTAssertEqual(parse("@목표: 3분\n가").targetSeconds, 180)
        XCTAssertEqual(parse("@목표: 90초\n가").targetSeconds, 90)
        XCTAssertEqual(parse("@목표: 2분 30초\n가").targetSeconds, 150)
        XCTAssertEqual(parse("@목표: 2분30초\n가").targetSeconds, 150)
        XCTAssertEqual(parse("@목표: 3:00\n가").targetSeconds, 180)
        XCTAssertEqual(parse("@목표: 2:30\n가").targetSeconds, 150)
        XCTAssertEqual(parse("@목표: 1:02:03\n가").targetSeconds, 3723)
        XCTAssertEqual(parse("@목표: 약 3:00 정도\n가").targetSeconds, 180)
        XCTAssertEqual(parse("@목표: 3：30\n가").targetSeconds, 210)
        XCTAssertEqual(parse("@목표: 999999999999999999999999:00:00\n가").targetSeconds, 359_999)
        XCTAssertEqual(parse("@목표: 150\n가").targetSeconds, 150)
        XCTAssertEqual(parse("@목표: 1시간 5분\n가").targetSeconds, 3900)
        XCTAssertEqual(parse("@목표: 1.5분\n가").targetSeconds, 90)
        XCTAssertEqual(parse("@목표: 약 3분\n가").targetSeconds, 180)
        XCTAssertEqual(parse("@목표: 3 min\n가").targetSeconds, 180)
        XCTAssertEqual(parse("@목표: 45s\n가").targetSeconds, 45)
        XCTAssertEqual(parse("@목표： ３분\n가").targetSeconds, 180)
        XCTAssertNil(parse("가").targetSeconds)
        XCTAssertNil(parse("@목표: 0\n가").targetSeconds)
    }

    func testUnreadableTargetIsIgnoredWithWarning() {
        let script = parse("@목표: 넉넉히\n가")
        XCTAssertNil(script.targetSeconds)
        XCTAssertEqual(script.warnings, ["@목표 값을 읽지 못했습니다: 넉넉히"])
    }

    func testLastMetadataWins() {
        let script = parse("@제목: 처음\n@속도: 200\n@목표: 1분\n가\n\n@제목: 나중\n@속도: 350\n@목표: 2분\n나")
        XCTAssertEqual(script.title, "나중")
        XCTAssertEqual(script.charsPerMinute, 350)
        XCTAssertEqual(script.targetSeconds, 120)
    }

    func testMetadataAnywhereNeverShownAndDoesNotSplitCue() {
        let script = parse("가\n@속도: 300\n나\n\n다\n\n@제목: 맨 끝에 쓴 제목")
        XCTAssertEqual(script.cues.map(\.lines), [[say("가"), say("나")], [say("다")]])
        XCTAssertEqual(script.title, "맨 끝에 쓴 제목")
        XCTAssertEqual(script.charsPerMinute, 300)
    }

    func testMetadataOnlyRunMakesNoCue() {
        let script = parse("@제목: 제목만\n@속도: 300\n\n가")
        XCTAssertEqual(script.cues.count, 1)
        XCTAssertEqual(script.cues[0].id, 0)
    }

    func testUnknownKeyWarnsAndIsIgnored() {
        let script = parse("@메모: 나중에 고치기\n가")
        XCTAssertEqual(script.cues.map(\.lines), [[say("가")]])
        XCTAssertEqual(script.warnings, ["알 수 없는 설정: @메모"])
    }

    func testSameUnknownKeyWarnsOnce() {
        XCTAssertEqual(parse("@메모: 하나\n@메모: 둘\n@색: 빨강\n가").warnings, ["알 수 없는 설정: @메모", "알 수 없는 설정: @색"])
    }

    func testAtLineThatIsNotMetadataIsSpoken() {
        XCTAssertEqual(allLines("@홍길동 님 감사합니다"), [say("@홍길동 님 감사합니다")])
        XCTAssertEqual(allLines("@"), [say("@")])
        XCTAssertEqual(allLines("@: 이름 없음"), [say("@: 이름 없음")])
        XCTAssertEqual(allLines("@ 제목: 띄어 쓴 골뱅이"), [say("@ 제목: 띄어 쓴 골뱅이")])
        XCTAssertEqual(allLines("@제목 없이 쌍점도 없음"), [say("@제목 없이 쌍점도 없음")])
        XCTAssertEqual(parse("@홍길동 님 감사합니다").warnings, [])
    }

    // MARK: 섹션 제목 (#)

    func testHeading() {
        let script = parse("# 오프닝\n안녕하세요.")
        XCTAssertEqual(script.sections, [Section(title: "오프닝", firstCue: 0)])
        XCTAssertEqual(script.cues.map(\.lines), [[say("안녕하세요.")]])
        XCTAssertEqual(script.cues[0].section, 0)
    }

    func testHeadingLevelsAndSpacing() {
        XCTAssertEqual(parse("## 둘째 단계\n가").sections.map(\.title), ["둘째 단계"])
        XCTAssertEqual(parse("###   빈칸 여럿  \n가").sections.map(\.title), ["빈칸 여럿"])
        XCTAssertEqual(parse("#\t탭 뒤 제목\n가").sections.map(\.title), ["탭 뒤 제목"])
        XCTAssertEqual(parse("#\u{3000}전각 빈칸 뒤 제목\n가").sections.map(\.title), ["전각 빈칸 뒤 제목"])
        XCTAssertEqual(parse("# 제목 안의 # 표시\n가").sections.map(\.title), ["제목 안의 # 표시"])
    }

    func testHeadingIsNeverACue() {
        let script = parse("# 하나\n\n# 둘\n\n# 셋")
        XCTAssertTrue(script.cues.isEmpty)
        XCTAssertEqual(script.sections.map(\.title), ["하나", "둘", "셋"])
        XCTAssertEqual(script.warnings, ["읽을 큐가 없습니다."])
    }

    func testHashWithoutSpaceIsSpoken() {
        let script = parse("#해시태그 달아 주세요\n##둘도 마찬가지")
        XCTAssertTrue(script.sections.isEmpty)
        XCTAssertEqual(script.cues.map(\.lines), [[say("#해시태그 달아 주세요"), say("##둘도 마찬가지")]])
    }

    func testBareHashIsIgnored() {
        for bare in ["#", "##", "#   ", "＃"] {
            let script = parse("가\n\(bare)\n나")
            XCTAssertTrue(script.sections.isEmpty, bare)
            XCTAssertEqual(script.cues.map(\.lines), [[say("가"), say("나")]], bare)
        }
    }

    func testHeadingClosesOpenCue() {
        let script = parse("앞 큐\n# 제목\n뒤 큐")
        XCTAssertEqual(script.cues.map(\.lines), [[say("앞 큐")], [say("뒤 큐")]])
        XCTAssertEqual(script.cues.map(\.section), [nil, 0])
        XCTAssertEqual(script.sections, [Section(title: "제목", firstCue: 1)])
    }

    // MARK: 지시 ([ ])

    func testDirectionWithTagAndText() {
        XCTAssertEqual(allLines("[화면] 설정 창 열기"), [direct("화면", "설정 창 열기")])
        XCTAssertEqual(allLines("[장면] 화면+얼굴"), [direct("장면", "화면+얼굴")])
        XCTAssertEqual(allLines("[ 화면 ]   설정 창 열기"), [direct("화면", "설정 창 열기")])
        XCTAssertEqual(allLines("[화면]설정 창 열기"), [direct("화면", "설정 창 열기")])
    }

    func testDirectionWithUnknownTagAndTextKeepsTheTag() {
        XCTAssertEqual(allLines("[손] 흔들기"), [direct("손", "흔들기")])
        XCTAssertEqual(allLines("[마우스 오른쪽] 메뉴 열기"), [direct("마우스 오른쪽", "메뉴 열기")])
    }

    func testBracketOnlyWithKnownTagFirst() {
        XCTAssertEqual(allLines("[카메라 보고 인사]"), [direct("카메라", "보고 인사")])
        XCTAssertEqual(allLines("[화면 설정 창 열기]"), [direct("화면", "설정 창 열기")])
        XCTAssertEqual(allLines("[자막   여기서 시작]"), [direct("자막", "여기서 시작")])
        XCTAssertEqual(allLines("[장면 얼굴 크게]"), [direct("장면", "얼굴 크게")])
    }

    func testBracketOnlyExactlyKnownTag() {
        for tag in ["화면", "장면", "카메라", "자막"] {
            XCTAssertEqual(allLines("[\(tag)]"), [direct(tag, "")], tag)
        }
        XCTAssertEqual(allLines("[ 화면 ]"), [direct("화면", "")])
    }

    func testBracketOnlyWithoutKnownTagIsGeneric() {
        XCTAssertEqual(allLines("[물 마시기]"), [direct("", "물 마시기")])
        XCTAssertEqual(allLines("[인사]"), [direct("", "인사")])
        // 아는 이름이 첫 낱말이 아니면 일반 지시다.
        XCTAssertEqual(allLines("[큰 화면 보기]"), [direct("", "큰 화면 보기")])
        XCTAssertEqual(allLines("[화면전환]"), [direct("", "화면전환")])
    }

    func testEmptyBrackets() {
        XCTAssertEqual(allLines("[] 설정 창 열기"), [direct("", "설정 창 열기")])
        XCTAssertEqual(allLines("[]"), [direct("", "")])
    }

    func testBracketWithoutCloseIsSpoken() {
        XCTAssertEqual(allLines("[화면 설정 창 열기"), [say("[화면 설정 창 열기")])
        XCTAssertEqual(allLines("["), [say("[")])
    }

    func testBracketInMiddleIsOrdinaryText() {
        XCTAssertEqual(allLines("여기서 [화면] 을 봅니다"), [say("여기서 [화면] 을 봅니다")])
    }

    func testNestedBrackets() {
        XCTAssertEqual(allLines("[화면 [설정] 창] 열기"), [direct("화면 [설정] 창", "열기")])
        XCTAssertEqual(allLines("[화면] [설정] 열기"), [direct("화면", "[설정] 열기")])
        // 짝이 안 맞으면 처음 나온 닫는 괄호까지.
        XCTAssertEqual(allLines("[화면 [설정] 열기"), [direct("화면 [설정", "열기")])
    }

    func testDirectionTextKeepsStarsAndSlashes() {
        // 강조와 숨표는 읽을 말에만 있다.
        XCTAssertEqual(allLines("[화면] *설정* / 창 열기"), [direct("화면", "*설정* / 창 열기")])
    }

    // MARK: 쉼

    func testPauseInsideBrackets() {
        XCTAssertEqual(allLines("[쉼 2초]"), [rest(2)])
        XCTAssertEqual(allLines("[쉼 2]"), [rest(2)])
        XCTAssertEqual(allLines("[쉼 1.5초]"), [rest(1.5)])
        XCTAssertEqual(allLines("[쉼 0.5s]"), [rest(0.5)])
        XCTAssertEqual(allLines("[쉼 3 sec]"), [rest(3)])
        XCTAssertEqual(allLines("[쉼 약 4초 정도]"), [rest(4)])
        XCTAssertEqual(allLines("[쉼 ２초]"), [rest(2)])
    }

    func testPauseAfterBrackets() {
        XCTAssertEqual(allLines("[쉼] 2초"), [rest(2)])
        XCTAssertEqual(allLines("[쉼] 2"), [rest(2)])
        XCTAssertEqual(allLines("[쉼]2.5초"), [rest(2.5)])
        XCTAssertEqual(allLines("[쉼] 3초 동안 물 마시기"), [rest(3)])
    }

    func testPauseWithoutNumberIsOneSecond() {
        XCTAssertEqual(allLines("[쉼]"), [rest(1)])
        XCTAssertEqual(allLines("[쉼 잠깐]"), [rest(1)])
        XCTAssertEqual(allLines("[쉼] 잠깐"), [rest(1)])
    }

    func testPauseTakesFirstNumber() {
        XCTAssertEqual(allLines("[쉼 2초 3초]"), [rest(2)])
        XCTAssertEqual(allLines("[쉼] 1 2 3"), [rest(1)])
    }

    func testPauseMinutesAndLimits() {
        XCTAssertEqual(allLines("[쉼 1분]"), [rest(60)])
        XCTAssertEqual(allLines("[쉼 1분 30초]"), [rest(90)])
        XCTAssertEqual(allLines("[쉼 0]"), [rest(0)])
        XCTAssertEqual(allLines("[쉼 99999999999999999999999999999999999999999999초]"), [rest(3600)])
    }

    func testPauseWrittenWithoutSpace() {
        XCTAssertEqual(allLines("[쉼2초]"), [rest(2)])
        XCTAssertEqual(allLines("[쉼3]"), [rest(3)])
    }

    func testPauseTextIsEmptyAndOnlyPauseTagHasSeconds() {
        for line in allLines("[쉼 2초]\n[쉼] 2초\n[쉼]\n[화면 2초 기다리기]\n[화면] 2초\n[2초 쉬기]\n[쉼표 찍기]") {
            guard case .direction(let tag, let text, let pause) = line else { return XCTFail("지시가 아니다: \(line)") }
            if tag == "쉼" {
                XCTAssertEqual(text, "")
                XCTAssertNotNil(pause)
            } else {
                XCTAssertNil(pause, "\(line)")
            }
        }
        XCTAssertEqual(allLines("[쉼표 찍기]"), [direct("", "쉼표 찍기")])
    }

    func testPauseTagWithOtherWordsBeforeTextIsOrdinaryDirection() {
        // 대괄호 뒤에 글이 있으면 대괄호 안 전체가 이름이다. 자동 넘김은 여기서 진행자를 기다린다.
        XCTAssertEqual(allLines("[쉼 2초] 숨 고르기"), [direct("쉼 2초", "숨 고르기")])
    }

    // MARK: 연기 메모 (( ))

    func testNoteThenSpoken() {
        XCTAssertEqual(allLines("(웃으며) 저도 그랬어요."), [.note("웃으며"), say("저도 그랬어요.")])
        XCTAssertEqual(allLines("(웃으며)저도 그랬어요."), [.note("웃으며"), say("저도 그랬어요.")])
        XCTAssertEqual(allLines("( 작게 )   저도 그랬어요."), [.note("작게"), say("저도 그랬어요.")])
    }

    func testNoteAlone() {
        XCTAssertEqual(allLines("(웃으며)"), [.note("웃으며")])
    }

    func testSpokenAfterNoteHasSpans() {
        XCTAssertEqual(allLines("(천천히) 오늘은 *절반*으로 / 줄여요."),
                       [.note("천천히"), .spoken([plain("오늘은 "), strong("절반"), plain("으로 "), breath, plain(" 줄여요.")])])
    }

    func testTextAfterNoteIsAlwaysSpoken() {
        XCTAssertEqual(allLines("(웃으며) [화면] 이건 읽을 말"), [.note("웃으며"), say("[화면] 이건 읽을 말")])
        XCTAssertEqual(allLines("(웃으며) (한 번 더) 읽을 말"), [.note("웃으며"), say("(한 번 더) 읽을 말")])
    }

    func testParenWithoutCloseIsSpoken() {
        XCTAssertEqual(allLines("(웃으며 저도 그랬어요."), [say("(웃으며 저도 그랬어요.")])
    }

    func testParenInMiddleIsOrdinaryText() {
        XCTAssertEqual(allLines("저도 (사실은) 그랬어요."), [say("저도 (사실은) 그랬어요.")])
    }

    func testNestedParens() {
        XCTAssertEqual(allLines("(웃으며 (작게)) 안녕"), [.note("웃으며 (작게)"), say("안녕")])
        XCTAssertEqual(allLines("(웃으며 (작게) 안녕"), [.note("웃으며 (작게"), say("안녕")])
    }

    func testEmptyNote() {
        XCTAssertEqual(allLines("() 안녕"), [say("안녕")])
        XCTAssertTrue(parse("()").cues.isEmpty)
    }

    // MARK: 전각 표시 (규칙 2)

    func testFullWidthBrackets() {
        XCTAssertEqual(allLines("［화면］ 설정 창 열기"), [direct("화면", "설정 창 열기")])
        XCTAssertEqual(allLines("【화면】 설정 창 열기"), [direct("화면", "설정 창 열기")])
        XCTAssertEqual(allLines("【카메라 보고 인사】"), [direct("카메라", "보고 인사")])
        XCTAssertEqual(allLines("【쉼 2초】"), [rest(2)])
        XCTAssertEqual(allLines("［쉼］ 2초"), [rest(2)])
        XCTAssertEqual(allLines("[화면］ 섞어 써도 된다"), [direct("화면", "섞어 써도 된다")])
    }

    func testFullWidthParens() {
        XCTAssertEqual(allLines("（웃으며） 저도 그랬어요."), [.note("웃으며"), say("저도 그랬어요.")])
        XCTAssertEqual(allLines("（웃으며) 저도 그랬어요."), [.note("웃으며"), say("저도 그랬어요.")])
    }

    func testFullWidthHash() {
        let script = parse("＃ 오프닝\n가\n\n＃＃\u{3000}본론\n나")
        XCTAssertEqual(script.sections, [Section(title: "오프닝", firstCue: 0), Section(title: "본론", firstCue: 1)])
        XCTAssertEqual(allLines("＃해시"), [say("＃해시")])
    }

    func testFullWidthStar() {
        XCTAssertEqual(spans("오늘은 ＊절반＊으로 줄여요."), [plain("오늘은 "), strong("절반"), plain("으로 줄여요.")])
        XCTAssertEqual(spans("오늘은 *절반＊으로 줄여요."), [plain("오늘은 "), strong("절반"), plain("으로 줄여요.")])
    }

    func testFullWidthAtAndColon() {
        let script = parse("＠제목： 전각으로 쓴 제목\n@속도：300\n＠목표 ： 3분\n가")
        XCTAssertEqual(script.title, "전각으로 쓴 제목")
        XCTAssertEqual(script.charsPerMinute, 300)
        XCTAssertEqual(script.targetSeconds, 180)
        XCTAssertEqual(script.cues.map(\.lines), [[say("가")]])
        XCTAssertEqual(parse("＠메모： 뭔가\n가").warnings, ["알 수 없는 설정: @메모"])
    }

    func testFullWidthCharactersInOrdinaryTextAreNotRewritten() {
        for text in [
            "가격은 （세금 포함） 만 원입니다",
            "별표 ＊ 하나는 그대로",
            "문장 안의 ［괄호］ 와 【괄호】",
            "시간： 3시",
            "번호 ＃１ 그리고 ＠이름",
            "［닫는 괄호가 없는 줄",
            "（닫는 괄호가 없는 줄",
        ] {
            XCTAssertEqual(allLines(text), [say(text)], text)
        }
    }

    func testTitleValueIsNotRewritten() {
        XCTAssertEqual(parse("@제목: ［특집］ ＊별＊ 이야기\n가").title, "［특집］ ＊별＊ 이야기")
    }

    // MARK: 역빗금 (규칙 3)

    func testLeadingBackslashForcesSpoken() {
        XCTAssertEqual(allLines("\\[화면] 이건 읽을 말"), [say("[화면] 이건 읽을 말")])
        XCTAssertEqual(allLines("\\(웃으며) 이것도 읽을 말"), [say("(웃으며) 이것도 읽을 말")])
        XCTAssertEqual(allLines("\\// 주석이 아닌 말"), [say("// 주석이 아닌 말")])
        XCTAssertEqual(allLines("\\ 빈칸 뒤의 말"), [say("빈칸 뒤의 말")])
        XCTAssertEqual(allLines("\\보통 말"), [say("보통 말")])
    }

    func testLeadingBackslashKeepsHeadingAndMetadataOut() {
        let script = parse("\\# 제목이 아닌 말\n\\@제목: 설정이 아닌 말", file: "파일.txt")
        XCTAssertTrue(script.sections.isEmpty)
        XCTAssertEqual(script.title, "파일")
        XCTAssertEqual(script.cues.map(\.lines), [[say("# 제목이 아닌 말"), say("@제목: 설정이 아닌 말")]])
        XCTAssertEqual(script.warnings, [])
    }

    func testForcedSpokenLineStillHasSpans() {
        XCTAssertEqual(allLines("\\[속보] 오늘은 *절반* / 입니다"),
                       [.spoken([plain("[속보] 오늘은 "), strong("절반"), plain(" "), breath, plain(" 입니다")])])
    }

    func testLoneBackslashMakesNoLine() {
        XCTAssertTrue(parse("\\").cues.isEmpty)
        XCTAssertEqual(parse("가\n\\\n나").cues.map(\.lines), [[say("가"), say("나")]])
    }

    func testEscapedStarAndSlashAreLiteral() {
        XCTAssertEqual(spans("별 \\*하나\\* 는 그대로"), [plain("별 *하나* 는 그대로")])
        XCTAssertEqual(spans("둘 중 \\/ 하나"), [plain("둘 중 / 하나")])
        XCTAssertEqual(spans("끝의 빗금 \\/"), [plain("끝의 빗금 /")])
        XCTAssertEqual(spans("전각 별 \\＊도\\＊ 그대로"), [plain("전각 별 ＊도＊ 그대로")])
        XCTAssertEqual(spans("\\*맨 앞의 별* 도 그대로"), [plain("*맨 앞의 별* 도 그대로")])
        XCTAssertEqual(spans("\\/ 로 시작"), [plain("/ 로 시작")])
    }

    func testEscapedStarDoesNotPairWithRealStar() {
        XCTAssertEqual(spans("\\*가* 나 *다*"), [plain("*가"), strong(" 나 "), plain("다*")])
        XCTAssertEqual(spans("*가\\*나*"), [strong("가*나")])
    }

    func testOtherBackslashesStay() {
        XCTAssertEqual(spans("경로는 C:\\Users\\me 입니다"), [plain("경로는 C:\\Users\\me 입니다")])
        XCTAssertEqual(spans("끝의 역빗금 \\"), [plain("끝의 역빗금 \\")])
    }
}
