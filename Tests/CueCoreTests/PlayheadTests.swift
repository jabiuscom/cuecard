import XCTest
@testable import CueCore

/// 큐 자리 옮기기와, 파일을 다시 읽은 뒤 자리 찾기.
final class PlayheadTests: XCTestCase {
    private let moves: [Command] = [.next, .prev, .nextSection, .prevSection, .restart]

    /// 주어진 자리에서 명령 하나를 한 뒤의 자리와 돌려준 값.
    private func step(_ command: Command, from index: Int, in script: Script) -> (index: Int, moved: Bool) {
        var playhead = Playhead(index: index)
        let moved = playhead.apply(command, in: script)
        return (playhead.index, moved)
    }

    // MARK: 빈 대본

    func testEmptyScriptNothingMoves() {
        for script in [Script.empty, parse(""), parse("# 섹션만\n\n# 둘")] {
            for command in Command.allCases {
                let result = step(command, from: 0, in: script)
                XCTAssertEqual(result.index, 0, "\(command)")
                XCTAssertFalse(result.moved, "\(command)")
            }
        }
    }

    func testDefaultIndexIsZero() {
        XCTAssertEqual(Playhead().index, 0)
    }

    // MARK: 다음, 이전

    func testNextWalksToEndCardAndStops() {
        let script = makeScript(cues: 3)
        var playhead = Playhead()
        XCTAssertTrue(playhead.apply(.next, in: script))
        XCTAssertEqual(playhead.index, 1)
        XCTAssertTrue(playhead.apply(.next, in: script))
        XCTAssertEqual(playhead.index, 2)
        XCTAssertTrue(playhead.apply(.next, in: script), "마지막 큐 다음은 끝 카드")
        XCTAssertEqual(playhead.index, 3)
        XCTAssertFalse(playhead.apply(.next, in: script), "끝 카드에서는 더 가지 않는다")
        XCTAssertEqual(playhead.index, 3)
    }

    func testPrevWalksBackAndStopsAtZero() {
        let script = makeScript(cues: 3)
        var playhead = Playhead(index: 3)
        XCTAssertTrue(playhead.apply(.prev, in: script), "끝 카드에서 마지막 큐로")
        XCTAssertEqual(playhead.index, 2)
        XCTAssertTrue(playhead.apply(.prev, in: script))
        XCTAssertTrue(playhead.apply(.prev, in: script))
        XCTAssertEqual(playhead.index, 0)
        XCTAssertFalse(playhead.apply(.prev, in: script))
        XCTAssertEqual(playhead.index, 0)
    }

    func testSingleCueScript() {
        let script = makeScript(cues: 1)
        XCTAssertEqual(step(.next, from: 0, in: script).index, 1)
        XCTAssertFalse(step(.next, from: 1, in: script).moved)
        XCTAssertEqual(step(.prev, from: 1, in: script).index, 0)
    }

    // MARK: 처음으로

    func testRestart() {
        let script = makeScript(cues: 5, sections: [0, 2])
        for start in 1...5 {
            let result = step(.restart, from: start, in: script)
            XCTAssertEqual(result.index, 0)
            XCTAssertTrue(result.moved)
        }
        XCTAssertFalse(step(.restart, from: 0, in: script).moved)
    }

    // MARK: 다음 섹션

    func testNextSection() {
        let script = makeScript(cues: 7, sections: [0, 2, 5])
        XCTAssertEqual(step(.nextSection, from: 0, in: script).index, 2, "지금 자리에서 시작하는 섹션은 건너뛴다")
        XCTAssertEqual(step(.nextSection, from: 1, in: script).index, 2)
        XCTAssertEqual(step(.nextSection, from: 2, in: script).index, 5)
        XCTAssertEqual(step(.nextSection, from: 4, in: script).index, 5)
        for start in [5, 6, 7] {
            let result = step(.nextSection, from: start, in: script)
            XCTAssertEqual(result.index, start, "뒤에 섹션이 없으면 그대로")
            XCTAssertFalse(result.moved)
        }
    }

    func testNextSectionFromCuesBeforeFirstSection() {
        let script = makeScript(cues: 6, sections: [2, 4])
        XCTAssertEqual(step(.nextSection, from: 0, in: script).index, 2)
        XCTAssertEqual(step(.nextSection, from: 1, in: script).index, 2)
        XCTAssertEqual(step(.nextSection, from: 2, in: script).index, 4)
    }

    func testNextSectionSkipsEmptySections() {
        // 빈 섹션은 다음 섹션과 같은 자리를 가리킨다.
        let script = makeScript(cues: 6, sections: [0, 2, 2, 4])
        XCTAssertEqual(step(.nextSection, from: 0, in: script).index, 2)
        XCTAssertEqual(step(.nextSection, from: 2, in: script).index, 4)
    }

    func testNextSectionDoesNotJumpToEndCard() {
        // 큐 없이 끝난 섹션은 firstCue 가 cues.count 다. 거기로 건너뛰지 않는다.
        let script = parse("# 하나\n가\n\n나\n\n# 끝에 있는 빈 섹션")
        XCTAssertEqual(script.sections.map(\.firstCue), [0, 2])
        for start in 0...2 {
            let result = step(.nextSection, from: start, in: script)
            XCTAssertEqual(result.index, start)
            XCTAssertFalse(result.moved)
        }
    }

    func testNextSectionWithoutSections() {
        let script = makeScript(cues: 4)
        for start in 0...4 {
            XCTAssertFalse(step(.nextSection, from: start, in: script).moved)
        }
    }

    // MARK: 이전 섹션

    func testPrevSection() {
        let script = makeScript(cues: 7, sections: [0, 2, 5])
        XCTAssertEqual(step(.prevSection, from: 3, in: script).index, 2, "섹션 중간이면 그 섹션의 처음")
        XCTAssertEqual(step(.prevSection, from: 4, in: script).index, 2)
        XCTAssertEqual(step(.prevSection, from: 2, in: script).index, 0, "섹션의 처음이면 앞 섹션의 처음")
        XCTAssertEqual(step(.prevSection, from: 5, in: script).index, 2)
        XCTAssertEqual(step(.prevSection, from: 6, in: script).index, 5)
        XCTAssertEqual(step(.prevSection, from: 1, in: script).index, 0)
        let atStart = step(.prevSection, from: 0, in: script)
        XCTAssertEqual(atStart.index, 0)
        XCTAssertFalse(atStart.moved)
    }

    func testPrevSectionFromEndCard() {
        let script = makeScript(cues: 7, sections: [0, 2, 5])
        XCTAssertEqual(step(.prevSection, from: 7, in: script).index, 5)
        let trailing = parse("# 하나\n가\n\n나\n\n# 둘\n다\n\n# 끝에 있는 빈 섹션")
        XCTAssertEqual(step(.prevSection, from: 3, in: trailing).index, 2)
    }

    func testPrevSectionBeforeOrAtFirstSectionGoesToZero() {
        let script = makeScript(cues: 6, sections: [2, 4])
        XCTAssertEqual(step(.prevSection, from: 1, in: script).index, 0, "첫 섹션보다 앞")
        XCTAssertEqual(step(.prevSection, from: 2, in: script).index, 0, "첫 섹션의 처음")
        XCTAssertEqual(step(.prevSection, from: 3, in: script).index, 2)
        XCTAssertEqual(step(.prevSection, from: 4, in: script).index, 2)
        XCTAssertFalse(step(.prevSection, from: 0, in: script).moved)
    }

    func testPrevSectionSkipsEmptySections() {
        let script = makeScript(cues: 6, sections: [0, 2, 2, 4])
        XCTAssertEqual(step(.prevSection, from: 4, in: script).index, 2)
        XCTAssertEqual(step(.prevSection, from: 2, in: script).index, 0)
    }

    func testPrevSectionWithoutSectionsGoesToZero() {
        let script = makeScript(cues: 4)
        XCTAssertEqual(step(.prevSection, from: 3, in: script).index, 0)
        XCTAssertEqual(step(.prevSection, from: 4, in: script).index, 0)
        XCTAssertFalse(step(.prevSection, from: 0, in: script).moved)
    }

    func testSectionJumpsOnParsedScript() {
        let script = parse("머리말\n\n# 하나\n가\n\n나\n\n# 둘\n다\n\n라")
        XCTAssertEqual(script.sections.map(\.firstCue), [1, 3])
        var playhead = Playhead()
        XCTAssertTrue(playhead.apply(.nextSection, in: script))
        XCTAssertEqual(playhead.index, 1)
        XCTAssertTrue(playhead.apply(.nextSection, in: script))
        XCTAssertEqual(playhead.index, 3)
        XCTAssertFalse(playhead.apply(.nextSection, in: script))
        XCTAssertTrue(playhead.apply(.next, in: script))
        XCTAssertTrue(playhead.apply(.prevSection, in: script))
        XCTAssertEqual(playhead.index, 3)
        XCTAssertTrue(playhead.apply(.prevSection, in: script))
        XCTAssertEqual(playhead.index, 1)
        XCTAssertTrue(playhead.apply(.prevSection, in: script))
        XCTAssertEqual(playhead.index, 0)
    }

    // MARK: 돌려주는 값과 범위

    func testApplyReturnsTrueOnlyWhenIndexChanged() {
        let script = makeScript(cues: 6, sections: [0, 2, 2, 4, 6])
        for start in 0...6 {
            for command in Command.allCases {
                var playhead = Playhead(index: start)
                let moved = playhead.apply(command, in: script)
                XCTAssertEqual(moved, playhead.index != start, "\(command) @\(start)")
                XCTAssertTrue((0...6).contains(playhead.index), "\(command) @\(start)")
            }
        }
    }

    func testOtherCommandsDoNothing() {
        let script = makeScript(cues: 4, sections: [0, 2])
        for command in Command.allCases where !moves.contains(command) {
            let result = step(command, from: 2, in: script)
            XCTAssertEqual(result.index, 2, "\(command)")
            XCTAssertFalse(result.moved, "\(command)")
        }
    }

    func testOutOfRangeIndexIsBroughtBackIn() {
        let script = makeScript(cues: 3)
        XCTAssertEqual(step(.next, from: 99, in: script).index, 3)
        XCTAssertEqual(step(.prev, from: 99, in: script).index, 2)
        XCTAssertEqual(step(.prev, from: -5, in: script).index, 0)
        XCTAssertEqual(step(.next, from: -5, in: script).index, 1)
        XCTAssertEqual(step(.next, from: 4, in: Script.empty).index, 0)
    }

    // MARK: 다시 읽은 뒤 자리 찾기

    private func script(_ cues: [String]) -> Script { parse(cues.joined(separator: "\n\n")) }

    func testRelocateSameScriptKeepsIndex() {
        let old = script(["가", "나", "다"])
        for index in 0...3 {
            XCTAssertEqual(Playhead.relocate(index, from: old, to: old), index)
        }
    }

    func testRelocateEndCardStaysAtEnd() {
        let old = script(["가", "나", "다"])
        XCTAssertEqual(Playhead.relocate(3, from: old, to: script(["가", "나", "다", "라", "마"])), 5)
        XCTAssertEqual(Playhead.relocate(3, from: old, to: script(["가"])), 1)
        XCTAssertEqual(Playhead.relocate(3, from: old, to: Script.empty), 0)
        XCTAssertEqual(Playhead.relocate(9, from: old, to: script(["가", "나"])), 2, "범위를 넘은 자리도 끝 카드로 본다")
    }

    func testRelocateFollowsCueWhenLinesAreAddedBefore() {
        let old = script(["가", "나", "다"])
        let new = script(["새 큐", "또 새 큐", "가", "나", "다"])
        XCTAssertEqual(Playhead.relocate(0, from: old, to: new), 2)
        XCTAssertEqual(Playhead.relocate(1, from: old, to: new), 3)
        XCTAssertEqual(Playhead.relocate(2, from: old, to: new), 4)
    }

    func testRelocateFollowsCueWhenLinesAreRemovedBefore() {
        let old = script(["가", "나", "다", "라"])
        let new = script(["다", "라"])
        XCTAssertEqual(Playhead.relocate(2, from: old, to: new), 0)
        XCTAssertEqual(Playhead.relocate(3, from: old, to: new), 1)
    }

    func testRelocateEditedCueStaysAtSameNumber() {
        let old = script(["가", "나", "다"])
        XCTAssertEqual(Playhead.relocate(1, from: old, to: script(["가", "나를 고침", "다"])), 1)
    }

    func testRelocateWithoutMatchClampsToLastCue() {
        let old = script(["가", "나", "다", "라"])
        XCTAssertEqual(Playhead.relocate(3, from: old, to: script(["하나", "둘"])), 1)
        XCTAssertEqual(Playhead.relocate(2, from: old, to: script(["하나"])), 0)
        XCTAssertEqual(Playhead.relocate(2, from: old, to: Script.empty), 0)
        XCTAssertEqual(Playhead.relocate(2, from: old, to: parse("# 섹션만")), 0)
    }

    func testRelocateChoosesNearestOfRepeatedCues() {
        let old = script(["[쉼 2초]", "가", "[쉼 2초]", "나", "[쉼 2초]"])
        let new = script(["처음에 하나 더", "[쉼 2초]", "가", "[쉼 2초]", "나", "[쉼 2초]"])
        XCTAssertEqual(Playhead.relocate(0, from: old, to: new), 1)
        XCTAssertEqual(Playhead.relocate(2, from: old, to: new), 3)
        XCTAssertEqual(Playhead.relocate(4, from: old, to: new), 5)
    }

    func testRelocateTieGoesToEarlierCue() {
        let old = script(["가", "나", "다", "라", "마"])
        let new = script(["가", "다", "x", "다", "마"])
        XCTAssertEqual(Playhead.relocate(2, from: old, to: new), 1)
    }

    func testRelocateMatchesCueWithSeveralLines() {
        let old = script(["가", "[화면] 설정 창\n여기를 *누릅니다*.\n(천천히) 기다립니다.", "다"])
        let new = script(["앞에 추가", "가", "[화면] 설정 창\n여기를 *누릅니다*.\n(천천히) 기다립니다.", "다"])
        XCTAssertEqual(Playhead.relocate(1, from: old, to: new), 2)
    }

    func testRelocateIgnoresPauseLength() {
        // 쉼의 초만 고친 큐는 같은 큐로 본다(matchKey 에 초는 들어가지 않는다).
        let old = script(["가", "[쉼 2초]", "다"])
        let new = script(["앞에 추가", "가", "[쉼 5초]", "다"])
        XCTAssertEqual(Playhead.relocate(1, from: old, to: new), 2)
    }

    func testRelocateTieUsesNeighboursFirst() {
        // 거리가 같은 후보가 둘이면 앞뒤 큐가 같은 쪽을 고른다.
        let old = script(["가", "[쉼]", "나", "[쉼]", "다"])
        let removed = script(["[쉼]", "나", "[쉼]", "다"])
        XCTAssertEqual(Playhead.relocate(3, from: old, to: removed), 2)
        XCTAssertEqual(Playhead.relocate(1, from: old, to: removed), 0)
    }

    func testRelocateFromEmptyOldScriptStartsAtZero() {
        XCTAssertEqual(Playhead.relocate(0, from: Script.empty, to: script(["가", "나"])), 0)
        XCTAssertEqual(Playhead.relocate(0, from: Script.empty, to: Script.empty), 0)
    }

    func testRelocateNegativeIndexIsTreatedAsFirstCue() {
        let old = script(["가", "나"])
        XCTAssertEqual(Playhead.relocate(-3, from: old, to: script(["새 큐", "가", "나"])), 1)
    }

    func testRelocateResultIsAlwaysInRange() {
        let scripts = [Script.empty, script(["가"]), script(["가", "나", "가"]), script(["나", "다", "라", "가", "마"])]
        for old in scripts {
            for new in scripts {
                for index in -1...(old.cues.count + 1) {
                    let result = Playhead.relocate(index, from: old, to: new)
                    XCTAssertTrue((0...new.cues.count).contains(result), "\(index): \(old.cues.count) → \(new.cues.count) = \(result)")
                }
            }
        }
    }
}
