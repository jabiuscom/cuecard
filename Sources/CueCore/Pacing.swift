import Foundation

/// 읽는 데 걸리는 시간 어림. 자동 넘김과 남은 시간 표시가 쓴다.
public enum Pacing {
    /// 읽을 말이 있는 큐가 화면에 머무는 가장 짧은 시간(초).
    public static let shortestSpoken: TimeInterval = 1.5
    /// 지시만 있는 큐를 남은 시간에 셈할 때의 시간(초).
    public static let directionOnly: TimeInterval = 3

    /// 글의 읽는 무게. 한글 한 자 1, 한자·가나 1, 숫자 1.5, 영문 0.6, 나머지(빈칸·문장부호 등)는 0.
    public static func weight(of text: String) -> Double {
        // 풀어 쓴 한글(자모)이 있으면 한 글자로 모아서 센다.
        let hasLooseJamo = text.unicodeScalars.contains { (0x1100...0x11FF).contains($0.value) }
        let source = hasLooseJamo ? text.precomposedStringWithCanonicalMapping : text
        return source.unicodeScalars.reduce(0) { $0 + weight(of: $1) }
    }

    /// 한 글자가 한 소리마디인 말(한글, 한자, 가나)이 들어 있는가.
    static func isSyllabic(_ text: String) -> Bool { text.precomposedStringWithCanonicalMapping.unicodeScalars.contains { weight(of: $0) == 1 } }

    /// 자동 넘김이 쓰는 무게. 한글·한자·가나가 섞인 글은 weight 그대로다(영문은 약어라 한 자씩 읽는다: OBS).
    /// 영어처럼 글자를 풀어 쓴 글은 한 자를 0.4 로 센다. 속도 280 이면 1분에 영어 150 낱말쯤이다.
    static func readingWeight(of text: String) -> Double {
        guard !isSyllabic(text) else { return weight(of: text) }
        return text.precomposedStringWithCanonicalMapping.unicodeScalars.reduce(0) { sum, scalar in
            let base = weight(of: scalar)
            if base == 1.5 { return sum + base }
            // 표에 없는 글자(키릴, 그리스, 아랍 등)도 글자면 센다. 낱자만 쓴 한글(ㅋㅋㅋ)은 읽지 않는다.
            let jamo = (0x1100...0x11FF).contains(scalar.value) || (0x3131...0x318E).contains(scalar.value)
            return base > 0 || (scalar.properties.isAlphabetic && !jamo) ? sum + 0.4 : sum
        }
    }

    /// 큐 하나가 자동 넘김에서 머무는 시간. 읽을 말이 있으면 max(1.5, 무게 ÷ 속도 × 60) + 쉼, 쉼만 있으면 쉼, 지시만 있으면 0.
    public static func seconds(for cue: Cue, cpm: Int) -> TimeInterval {
        let pause = cue.pauseSeconds.isFinite ? max(cue.pauseSeconds, 0) : 0
        guard cue.hasSpoken else { return pause }
        let perMinute = Double(max(cpm, 1))
        return max(shortestSpoken, readingWeight(of: cue.spokenText) / perMinute * 60) + pause
    }

    /// index 번 큐부터 끝까지 걸리는 시간 어림. 읽을 말도 쉼도 없는 큐(지시만 있는 큐)는 3초로 센다.
    public static func estimate(_ script: Script, cpm: Int, from index: Int = 0) -> TimeInterval {
        let start = max(index, 0)
        guard start < script.cues.count else { return 0 }
        return script.cues[start...].reduce(0) { sum, cue in
            sum + (isDirectionOnly(cue) ? directionOnly : seconds(for: cue, cpm: cpm))
        }
    }

    private static func isDirectionOnly(_ cue: Cue) -> Bool {
        if cue.hasSpoken { return false }
        return !cue.lines.contains { if case .direction(_, _, .some) = $0 { return true } else { return false } }
    }

    private static func weight(of scalar: Unicode.Scalar) -> Double {
        switch scalar.value {
        case 0x30...0x39, 0xFF10...0xFF19:
            return 1.5   // 숫자 (전각 포함): "3" 은 "삼", "2026" 은 길게 읽는다
        case 0x41...0x5A, 0x61...0x7A, 0xFF21...0xFF3A, 0xFF41...0xFF5A:
            return 0.6   // 영문
        case 0xC0...0xD6, 0xD8...0xF6, 0xF8...0x24F:
            return 0.6   // 악센트 붙은 라틴 글자 (× ÷ 는 뺀다)
        case 0xAC00...0xD7A3:
            return 1     // 한글
        case 0x3041...0x3096, 0x30A1...0x30FA, 0x30FC, 0x31F0...0x31FF, 0xFF66...0xFF9D:
            return 1     // 가나
        case 0x3005, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x323AF:
            return 1     // 한자
        default:
            return 0
        }
    }
}
