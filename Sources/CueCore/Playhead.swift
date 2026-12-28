import Foundation

/// 지금 몇 번째 큐인가. index 는 0...cues.count 이고 cues.count 는 끝 카드다. 빈 대본에서는 아무것도 움직이지 않는다.
public struct Playhead: Equatable, Sendable {
    public var index: Int
    public init(index: Int = 0) { self.index = index }

    /// next, prev, nextSection, prevSection, restart 만 다룬다. 자리가 바뀌었으면 true.
    @discardableResult
    public mutating func apply(_ c: Command, in s: Script) -> Bool {
        let old = index
        let count = s.cues.count
        // 범위를 벗어난 자리는 먼저 안으로 들인다. 빈 대본이면 갈 곳이 0뿐이다.
        let here = min(max(index, 0), count)
        switch c {
        case .next:
            // 끝 카드에서 멈춘다.
            index = min(here + 1, count)
        case .prev:
            // 끝 카드에서는 마지막 큐로 간다.
            index = max(here - 1, 0)
        case .nextSection:
            // 지금 자리보다 뒤에서 시작하는 첫 섹션. 없으면 그대로.
            index = Self.sectionStarts(in: s).first { $0 > here } ?? here
        case .prevSection:
            // 섹션 중간이면 그 섹션의 처음, 처음에 있으면 앞 섹션의 처음. 앞에 섹션이 없으면 맨 처음.
            index = Self.sectionStarts(in: s).last { $0 < here } ?? 0
        case .restart:
            index = 0
        default:
            return false
        }
        return index != old
    }

    /// 파일을 다시 읽은 뒤 같은 큐의 새 자리.
    public static func relocate(_ index: Int, from old: Script, to new: Script) -> Int {
        let newCount = new.cues.count
        // 읽던 큐가 없었으면(빈 대본) 처음부터.
        guard newCount > 0, !old.cues.isEmpty else { return 0 }
        // 끝 카드에 있었으면 새 대본에서도 끝 카드.
        guard index < old.cues.count else { return newCount }
        let here = max(index, 0)
        let key = old.cues[here].matchKey
        let newKeys = new.cues.map(\.matchKey)
        let before = here > 0 ? old.cues[here - 1].matchKey : nil
        let after = here + 1 < old.cues.count ? old.cues[here + 1].matchKey : nil
        /// 앞뒤 큐까지 같은 정도. 같은 큐가 여러 번 나올 때(쉼 등) 거리가 같은 것끼리 가린다.
        func neighbours(_ i: Int) -> Int {
            let prev = i > 0 ? newKeys[i - 1] : nil
            let next = i + 1 < newCount ? newKeys[i + 1] : nil
            return (prev == before ? 1 : 0) + (next == after ? 1 : 0)
        }
        // 내용이 같은 큐 가운데 원래 자리에서 가장 가까운 것. 거리가 같으면 앞뒤가 더 닮은 것, 그것도 같으면 앞의 것.
        var best: Int?
        for i in newKeys.indices where newKeys[i] == key {
            guard let found = best else { best = i; continue }
            let nearer = abs(i - here) < abs(found - here)
            let asNear = abs(i - here) == abs(found - here)
            if nearer || (asNear && neighbours(i) > neighbours(found)) { best = i }
        }
        // 같은 큐가 없으면(읽던 큐를 고쳤으면) 같은 번호에 머문다.
        return best ?? min(here, newCount - 1)
    }

    /// 건너뛰기로 갈 수 있는 자리: 큐가 있는 섹션의 첫 큐. 작은 것부터, 겹치지 않게.
    /// 큐 없이 끝난 섹션(firstCue 가 cues.count)은 뺀다. 섹션 건너뛰기로 끝 카드에 가지는 않는다.
    static func sectionStarts(in s: Script) -> [Int] {
        let count = s.cues.count
        var starts: [Int] = []
        for start in s.sections.map(\.firstCue).sorted() where start >= 0 && start < count && starts.last != start {
            starts.append(start)
        }
        return starts
    }
}
