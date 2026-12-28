import Foundation

// 들은 말을 대본과 맞춰 언제 넘길지 정한다. 마이크도 화면도 모르는 순수한 계산이다.
//
// 음성 인식은 완벽하지 않다. 결과는 1초쯤 간격으로 오고, 문장 끝 두세 글자는 다음 말을 시작해야 나오기도 한다.
// 그래서 넘기는 길을 셋 둔다.
//   1) 큐의 끝까지 들렸다                       → 바로
//   2) 거의 끝까지 들렸고 목소리가 멈췄다           → 잠깐 뒤
//   3) 다음 큐의 첫마디가 들렸다                  → 바로. 끝을 바꿔 말했거나, 지시가 있어 기다리던 큐도 이 길로 따라간다

/// 견주는 단위. 한글·한자·가나·숫자는 한 글자, 영어 같은 말은 한 낱말이다.
struct VoiceUnit: Equatable {
    let text: String
    let isWord: Bool
    /// 남은 양을 셀 때의 무게. 낱말은 두 글자로 친다.
    var weight: Int { isWord ? 2 : 1 }

    /// 글을 단위로 쪼갠다. 문장부호와 빈칸은 버린다. breaks 는 쉬어 갈 만한 자리(문장부호, 숨표) 앞까지의 단위 수.
    static func split(_ text: String) -> (units: [VoiceUnit], breaks: Set<Int>) {
        var units: [VoiceUnit] = []
        var breaks: Set<Int> = []
        var word = ""
        func flush() {
            if !word.isEmpty { units.append(VoiceUnit(text: word, isWord: true)); word = "" }
        }
        for ch in text.precomposedStringWithCompatibilityMapping.lowercased() {
            if Pacing.isSyllabic(String(ch)) || ch.isNumber {
                flush()
                units.append(VoiceUnit(text: String(ch), isWord: false))
            } else if ch.isLetter {
                word.append(ch)
            } else if ch == "'" || ch == "’" {
                continue                                          // don't → dont
            } else {
                flush()
                if !ch.isWhitespace { breaks.insert(units.count) }
            }
        }
        flush()
        return (units, breaks)
    }

    /// 같으면 1, 비슷하게 들리는 것은 0.4, 다르면 -1.
    static func score(_ a: VoiceUnit, _ b: VoiceUnit) -> Double {
        if a.text == b.text { return 1 }
        guard a.isWord == b.isWord else { return -1 }
        if a.isWord { return similarWords(Array(a.text), Array(b.text)) ? 0.4 : -1 }
        // 한글 한 자는 첫소리·가운뎃소리·끝소리 셋 가운데 둘이 같으면 비슷한 것으로 본다(네/내, 게/께).
        guard let x = jamo(a.text), let y = jamo(b.text) else { return -1 }
        let same = (x.0 == y.0 ? 1 : 0) + (x.1 == y.1 ? 1 : 0) + (x.2 == y.2 ? 1 : 0)
        return same >= 2 ? 0.4 : -1
    }

    private static func jamo(_ text: String) -> (UInt32, UInt32, UInt32)? {
        guard let v = text.unicodeScalars.first?.value, (0xAC00...0xD7A3).contains(v) else { return nil }
        let i = v - 0xAC00
        return (i / 588, i % 588 / 28, i % 28)
    }

    private static func similarWords(_ a: [Character], _ b: [Character]) -> Bool {
        let longest = max(a.count, b.count)
        guard longest >= 3 else { return false }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var diagonal = row[0]
            row[0] = i
            for j in 1...max(b.count, 1) where j <= b.count {
                let old = row[j]
                row[j] = min(old + 1, row[j - 1] + 1, diagonal + (a[i - 1] == b[j - 1] ? 0 : 1))
                diagonal = old
            }
        }
        return Double(row[b.count]) <= Double(longest) * 0.4
    }
}

/// 대본 글(script)의 앞에서부터 들은 말(heard)이 어디까지 왔는지 찾는다.
struct VoiceMatch: Equatable {
    /// 대본 단위를 몇 개까지 읽었나.
    var reached = 0
    var score = 0.0
    /// 들은 말에서 맞춘 구간.
    var heardStart = 0
    var heardEnd = 0

    /// 들은 말은 아무 데서나 시작할 수 있고(앞의 군말은 공짜), 대본은 처음부터 맞춘다.
    /// 대본을 건너뛰거나 틀리게 말하면 1점, 군말이 끼면 0.5점을 잃는다. 점수가 가장 높은 자리가 읽은 자리다.
    static func find(_ script: ArraySlice<VoiceUnit>, in heard: ArraySlice<VoiceUnit>) -> VoiceMatch {
        let script = Array(script), base = heard.startIndex, heard = Array(heard)
        var best = VoiceMatch(heardStart: base, heardEnd: base)
        guard !script.isEmpty, !heard.isEmpty else { return best }
        // 한 줄 = 들은 말 j 개까지. 칸 = (점수, 맞추기 시작한 자리)
        var previous: [(Double, Int)] = Array(repeating: (0, 0), count: heard.count + 1)
        for j in 0...heard.count { previous[j] = (0, j) }
        for i in 1...script.count {
            var row: [(Double, Int)] = Array(repeating: (0, 0), count: heard.count + 1)
            row[0] = (-Double(i), 0)
            for j in 1...heard.count {
                let pair = VoiceUnit.score(script[i - 1], heard[j - 1])
                var cell = (previous[j - 1].0 + pair, previous[j - 1].1)
                if previous[j].0 - 1 > cell.0 { cell = (previous[j].0 - 1, previous[j].1) }
                if row[j - 1].0 - 0.5 > cell.0 { cell = (row[j - 1].0 - 0.5, row[j - 1].1) }
                row[j] = cell
                // 실제로 맞은 글자에서만 자리를 옮긴다. 점수가 같으면 더 뒤에 한 말(다시 읽은 것)을 고른다.
                if pair > 0, cell.0 >= best.score, cell.0 > 0 {
                    best = VoiceMatch(reached: i, score: cell.0, heardStart: base + cell.1, heardEnd: base + j)
                }
            }
            previous = row
        }
        return best
    }
}

public struct VoiceFollower {
    public enum Move: Equatable, Sendable {
        /// 지금 큐를 다 읽었다.
        case finished
        /// 이 큐의 첫마디를 말하기 시작했다.
        case jump(Int)
    }

    /// 지금 큐를 다 읽었는데 넘기지 않고 있다(지시가 있는 큐). 다음 큐의 첫마디를 기다린다.
    public private(set) var finished = false

    private var units: [VoiceUnit] = []
    private var breaks: Set<Int> = []
    private var next: (index: Int, head: [VoiceUnit])?
    private var heard: [VoiceUnit] = []
    /// 더 고쳐지지 않는 앞부분.
    private var settled: [VoiceUnit] = []
    /// 들은 말에서 지금 큐가 시작한 자리.
    private var base = 0
    private var match = VoiceMatch()

    public init() {}

    /// 새 큐로 옮겼다. 큐가 넘어간 까닭이 무엇이든(목소리, 단추, 단축키) 부른다.
    public mutating func begin(_ index: Int, in script: Script) {
        let cue = script.cues.indices.contains(index) ? script.cues[index] : nil
        // 숨표도 쉬어 갈 자리라 문장부호로 바꿔 넣는다.
        let text = (cue?.lines ?? []).compactMap { line -> String? in
            guard case .spoken(let spans) = line else { return nil }
            return spans.map { $0.kind == .breath ? "," : $0.text }.joined()
        }.joined(separator: " , ")
        (units, breaks) = VoiceUnit.split(text)
        finished = units.isEmpty

        // 다음에 읽을 큐의 첫마디. 지시나 쉼만 있는 큐는 건너뛰고 찾는다.
        next = nil
        if let target = script.cues.dropFirst(index + 1).first(where: \.hasSpoken) {
            let all = VoiceUnit.split(target.spokenText).units
            let head = Array(all.prefix(all.first?.isWord == true ? 5 : 8))
            // 지금 큐에도 나오는 말이면 가릴 수 없으므로 쓰지 않는다. 너무 짧은 첫마디도 우연히 맞기 쉽다.
            let clash = VoiceMatch.find(head[...], in: units[...]).score >= Double(head.count) * 0.5
            if head.reduce(0, { $0 + $1.weight }) >= 4, !clash { next = (target.id, head) }
        }
        // 지금 큐로 센 말은 다시 세지 않는다. jump 로 왔을 때는 첫마디가 이 큐의 것이라 남겨 둔다.
        base = min(pendingBase ?? heard.count, heard.count)
        pendingBase = nil
        match = VoiceMatch(heardStart: base, heardEnd: base)
    }
    private var pendingBase: Int?

    /// 듣기를 새로 시작했다.
    public mutating func clearHeard() { heard = []; settled = []; base = 0; pendingBase = nil; match = VoiceMatch() }

    /// 더 고쳐지지 않게 된 말을 뒤에 붙인다. 넘길지는 바로 다음 hear 에서 정한다.
    public mutating func settle(_ text: String) {
        settled += VoiceUnit.split(text).units
        // 한 시간을 말해도 느려지지 않게, 이미 지나간 큐의 말은 버린다.
        guard settled.count > 2000 else { return }
        let old = min(base, settled.count - 1000, heard.count)
        guard old > 0 else { return }
        settled.removeFirst(old); heard.removeFirst(old)
        base -= old
        match.heardStart = max(match.heardStart - old, 0); match.heardEnd = max(match.heardEnd - old, 0)
        pendingBase = pendingBase.map { max($0 - old, 0) }
    }

    /// settle 로 받은 것 뒤에 이어지는 말. 나중에 고쳐질 수 있어 매번 통째로 받는다.
    public mutating func hear(_ draft: String) -> Move? {
        let latest = settled + VoiceUnit.split(draft).units
        guard latest != heard else { return nil }
        heard = latest
        base = min(base, heard.count)
        // 아주 오래 머문 큐라도 계산이 늘지 않게, 뒤쪽만 본다.
        let from = max(base, heard.count - units.count * 3 - 60)
        if let next {
            let start = VoiceMatch.find(next.head[...], in: heard[from...])
            if start.score >= Double(next.head.count) * 0.7 {
                pendingBase = start.heardStart
                return .jump(next.index)
            }
        }
        guard !finished else { return nil }
        match = VoiceMatch.find(units[...], in: heard[from...])
        guard match.reached == units.count, enough else { return nil }
        return finish()
    }

    /// 목소리가 멈춘 지 몇 초인지. 말하는 중이면 0. 0.1초마다 부른다.
    public mutating func quiet(for seconds: Double) -> Move? {
        guard !finished, seconds > 0, heard.count > base else { return nil }
        let left = units.dropFirst(match.reached).reduce(0) { $0 + $1.weight }
        let total = units.reduce(0) { $0 + $1.weight }
        if total <= 3 {
            // "네." 같은 짧은 말은 잘못 알아듣기 쉽다. 무엇이든 말하고 멈췄으면 읽은 것으로 본다.
            return seconds >= 0.6 ? finish() : nil
        }
        guard match.reached > 0, enough, left <= min(3, total / 3) else { return nil }
        // 숨 쉴 자리에서 멈췄으면 뒤에 말이 더 있는 것일 수 있어 더 기다린다.
        return seconds >= (breaks.contains(match.reached) ? 1.5 : 0.4) ? finish() : nil
    }

    /// 드문드문 맞은 것은 읽은 것으로 치지 않는다.
    private var enough: Bool { match.score >= Double(match.reached) * 0.35 }

    private mutating func finish() -> Move {
        finished = true
        pendingBase = max(match.heardEnd, base)
        return .finished
    }
}

/// 소리 크기로 목소리가 멈춘 시간을 잰다. 방마다 바닥 소음이 달라서, 가장 조용했던 때를 바닥으로 삼아 그보다 뚜렷이 크면 말로 본다.
public struct VoiceGate: Sendable {
    private var floor: Double?
    private var quiet = 0.0

    public init() {}

    /// level 은 dB(0 이 가장 큼). 목소리가 멈춘 지 몇 초인지 돌려준다.
    public mutating func add(level: Double, seconds: Double) -> Double {
        let level = min(max(level, -80), 0)
        // 바닥은 조용해지면 바로 내려가고, 시끄러워지면 1초에 0.5dB 씩만 올라간다(긴 말을 소음으로 여기지 않게).
        let base = min(level, (floor ?? level) + 0.5 * seconds)
        floor = base
        quiet = level > max(base + 9, -55) ? 0 : quiet + seconds
        return quiet
    }
}
