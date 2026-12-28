import Foundation

// 대본 글 읽기. 쓰는 사람이 기억할 규칙은 하나다: 빈 줄이 다음 큐를 시작한다.
//
//   @제목: 듀오컷 소개 영상       설정 (@속도: 290, @목표: 3분 도 있다)
//   # 오프닝                     섹션 제목. 건너뛰기의 목표이고 큐는 아니다
//   안녕하세요.                   읽을 말
//   [화면] 설정 창 열기           지시: [이름] 할 일
//   [카메라 보고 인사]            대괄호만 있는 지시
//   [쉼 2초]  또는  [쉼] 2초      쉼
//   (웃으며) 저도 그랬어요.        연기 메모, 그 뒤는 읽을 말
//   오늘은 *절반*으로 / 줄여요.    *강조*, " / " 숨표
//   // 틀리면 여기만 다시          주석. 화면에 나오지 않는다
//   \[이 줄은 읽을 말]            맨 앞 역빗금: 줄 전체가 읽을 말
//
// 이름은 영어, 일본어, 중국어로도 쓸 수 있다: @title, @speed, @target, [Screen], [Scene], [Camera], [Caption], [Pause 2s]
//
// 숨표 조각(breath)은 " / " 자리에 들어간다. 앞뒤 글은 숨표 쪽 빈칸을 하나씩 그대로 가진다.
// 그래서 "가 / 나" 는 [plain "가 ", breath, plain " 나"] 가 되고, 화면은 숨표를 "/" 한 글자로 그리면 된다.

/// 글자 파일을 Script 로 바꾼다. 어떤 글이 들어와도 멈추지 않고, 고치면 좋은 점은 warnings 에 적는다.
public enum ScriptParser {
    /// 대괄호 안 첫 낱말로 알아보는 지시 이름.
    /// 화면 언어와 상관없이 모든 언어의 이름을 늘 알아본다. 영문은 소문자로 적어 두고, 대소문자를 가리지 않는다.
    public static let knownTags: Set<String> = [
        "화면", "장면", "카메라", "자막",
        "screen", "scene", "camera", "caption",
        "画面", "シーン", "カメラ", "字幕", "テロップ",
        "屏幕", "场景", "镜头",
    ]
    /// 쉼 지시의 이름. 어느 언어로 적었든 Script 에는 이 이름으로 들어간다.
    public static let pauseTag = "쉼"
    /// 쉼으로 알아보는 말.
    static let pauseWords = [pauseTag, "pause", "間", "ポーズ", "停顿"]
    private static let sceneTags: Set<String> = ["장면", "카메라", "scene", "camera", "シーン", "カメラ", "场景", "镜头"]

    /// 장면이나 카메라를 바꾸라는 지시인가(화면에서 색이 다르다).
    public static func isSceneTag(_ tag: String) -> Bool { sceneTags.contains(tag.lowercased()) }
    /// 읽을 말이 이보다 길면 나누라고 알려 준다.
    public static let longCueLimit = 90
    /// 영어처럼 글자를 풀어 쓰는 말의 한계. 같은 길이를 말해도 글자 수가 두 배쯤 된다.
    public static let longLatinCueLimit = 180
    /// 쉼 한 번의 가장 긴 시간(초).
    public static let longestPause: Double = 3600

    // MARK: 들어오는 문

    /// 파일 내용을 읽는다. 글자를 풀지 못하면 빈 대본과 알림 하나를 돌려준다.
    public static func parse(_ data: Data, fileName: String) -> Script {
        guard let text = decode(data) else {
            var script = Script.empty
            script.title = title(fromFileName: fileName)
            script.warnings = [Warning.unreadable]
            return script
        }
        return parse(text: text, fileName: fileName)
    }

    /// 이미 글자로 풀린 대본을 읽는다.
    public static func parse(text: String, fileName: String) -> Script {
        var builder = Builder()
        // 풀어 쓴 한글(ㅎ+ㅏ+ㄴ)을 한 글자로 모은다. 보이는 글은 같다.
        for line in splitLines(text.precomposedStringWithCanonicalMapping) {
            if line.isEmpty { builder.closeCue() } else { builder.read(line) }
        }
        return builder.finish(fileTitle: title(fromFileName: fileName))
    }

    // MARK: 글자 풀기

    /// 바이트를 글자로 바꾼다. UTF-8, 다음 CP949(윈도우 메모장의 한글), 다음 UTF-16 순서로 해 본다. 다 안 되면 nil.
    public static func decode(_ data: Data) -> String? {
        let bytes = [UInt8](data)
        // UTF-16 표시(BOM)가 있으면 물어볼 것 없이 UTF-16 이다. 이 바이트는 UTF-8 에도 CP949 에도 없다.
        if bytes.count >= 2 {
            if bytes[0] == 0xFF, bytes[1] == 0xFE, let text = utf16(bytes.dropFirst(2), littleEndian: true) { return text }
            if bytes[0] == 0xFE, bytes[1] == 0xFF, let text = utf16(bytes.dropFirst(2), littleEndian: false) { return text }
        }
        var body = bytes[...]
        if body.starts(with: [0xEF, 0xBB, 0xBF]) { body = body.dropFirst(3) }
        let utf8 = String(data: Data(body), encoding: .utf8)
        if let text = utf8, !hasNull(text) { return text }
        let korean = utf8 == nil ? String(data: Data(body), encoding: cp949) : nil
        if let text = korean, !hasNull(text) { return text }
        if let text = guessUTF16(bytes) { return text }
        // 0번 글자가 섞인 글. 줄을 나눌 때 그 글자는 버린다.
        return utf8 ?? korean
    }

    /// 한글 윈도우의 옛 글자표(CP949).
    static let cp949 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(0x0422))

    private static func hasNull(_ text: String) -> Bool { text.unicodeScalars.contains { $0.value == 0 } }

    /// 표시 없는 UTF-16. 영문·빈칸·줄바꿈은 한쪽 바이트가 0 이라, 0 이 어느 자리에 몰렸는지로 바이트 순서를 안다.
    private static func guessUTF16(_ bytes: [UInt8]) -> String? {
        guard bytes.count >= 2, bytes.count % 2 == 0 else { return nil }
        var evenZeros = 0
        var oddZeros = 0
        for (i, byte) in bytes.enumerated() where byte == 0 {
            if i % 2 == 0 { evenZeros += 1 } else { oddZeros += 1 }
        }
        guard evenZeros != oddZeros, let text = utf16(bytes[...], littleEndian: oddZeros > evenZeros) else { return nil }
        // 글에 나올 수 없는 글자(U+FFFE, U+FFFF)가 있으면 UTF-16 이 아니다.
        return text.unicodeScalars.contains { $0.value == 0xFFFE || $0.value == 0xFFFF } ? nil : text
    }

    /// 짝이 맞지 않는 글자가 하나라도 있으면 nil.
    private static func utf16(_ bytes: ArraySlice<UInt8>, littleEndian: Bool) -> String? {
        guard bytes.count % 2 == 0 else { return nil }
        var units: [UInt16] = []
        units.reserveCapacity(bytes.count / 2)
        var i = bytes.startIndex
        while i + 1 < bytes.endIndex {
            let a = UInt16(bytes[i])
            let b = UInt16(bytes[i + 1])
            units.append(littleEndian ? (b << 8 | a) : (a << 8 | b))
            i += 2
        }
        var scalars = String.UnicodeScalarView()
        var decoder = UTF16()
        var iterator = units.makeIterator()
        while true {
            switch decoder.decode(&iterator) {
            case .scalarValue(let scalar): scalars.append(scalar)
            case .emptyInput: return String(scalars)
            case .error: return nil
            }
        }
    }

    // MARK: 줄 나누기

    /// 줄바꿈(CRLF, CR, LF 모두)에서 나누고 줄마다 앞뒤 빈칸을 뗀다. 빈칸뿐인 줄은 빈 줄이 된다.
    static func splitLines(_ text: String) -> [[Character]] {
        var lines: [[Character]] = []
        var current = String.UnicodeScalarView()
        var afterCR = false
        func flush() {
            lines.append(Mark.trimmed(Array(String(current))[...]))
            current.removeAll(keepingCapacity: true)
        }
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x0D:
                flush()
                afterCR = true
            case 0x0A:
                // CR 바로 뒤의 LF 는 같은 줄바꿈이다.
                if afterCR { afterCR = false } else { flush() }
            case 0x0B, 0x0C, 0x85, 0x2028, 0x2029:
                flush()
                afterCR = false
            case 0x00:
                afterCR = false
            default:
                current.append(scalar)
                afterCR = false
            }
        }
        flush()
        return lines
    }

    /// 파일 이름에서 확장자를 뗀 것. @제목 이 없을 때의 제목이다.
    static func title(fromFileName fileName: String) -> String {
        let name = (fileName as NSString).lastPathComponent.precomposedStringWithCanonicalMapping
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return name }
        let ext = name[name.index(after: dot)...]
        let looksLikeExtension = !ext.isEmpty && ext.count <= 8 && ext.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return looksLikeExtension ? String(name[..<dot]) : name
    }

    // MARK: 한 줄 풀기

    /// "@이름: 값" 이면 이름과 값. 아니면 nil(그 줄은 읽을 말이다).
    static func metadata(_ line: [Character]) -> (key: String, value: String)? {
        guard let first = line.first, Mark.isAt(first) else { return nil }
        var i = 1
        var key = ""
        while i < line.count, !Mark.isGap(line[i]), !Mark.isColon(line[i]) {
            key.append(line[i])
            i += 1
        }
        guard !key.isEmpty else { return nil }
        while i < line.count, Mark.isSpace(line[i]) { i += 1 }
        guard i < line.count, Mark.isColon(line[i]) else { return nil }
        return (key, String(Mark.trimmed(line[(i + 1)...])))
    }

    /// 여는 괄호(줄의 첫 글자)와 짝이 맞는 닫는 괄호의 자리. 안에 괄호가 또 있으면 짝을 세고, 짝이 안 맞으면 처음 나온 닫는 괄호로 한다.
    static func closing(in line: [Character], open: (Character) -> Bool, close: (Character) -> Bool) -> Int? {
        var depth = 0
        var firstClose: Int?
        for (i, ch) in line.enumerated() {
            if open(ch) {
                depth += 1
            } else if close(ch) {
                if firstClose == nil { firstClose = i }
                depth -= 1
                if depth <= 0 { return i }
            }
        }
        return firstClose
    }

    /// 대괄호 안의 글(inside)과 그 뒤의 글(rest)로 지시 한 줄을 만든다.
    static func direction(inside: String, rest: String) -> Line {
        let tag: String
        let text: String
        if !rest.isEmpty {
            tag = inside
            text = rest
        } else {
            let (head, tail) = firstWord(of: inside)
            if knownTags.contains(head.lowercased()) || pauseWords.contains(head.lowercased()) {
                tag = head
                text = tail
            } else if let glued = gluedPause(head) {
                // [쉼2초] 처럼 붙여 쓴 쉼.
                tag = pauseTag
                text = tail.isEmpty ? glued : glued + " " + tail
            } else {
                tag = ""
                text = inside
            }
        }
        guard pauseWords.contains(tag.lowercased()), tag == pauseTag || isPauseLength(text) else {
            return .direction(tag: tag, text: text, pause: nil)
        }
        let seconds = Clock.seconds(in: text).map { min(max($0, 0), longestPause) } ?? 1
        return .direction(tag: pauseTag, text: "", pause: seconds)
    }

    /// 쉼 뒤의 글이 비었거나 길이인가. "[Pause for effect]" 같은 말은 쉼이 아니라 지시로 남겨야 글이 사라지지 않는다.
    private static func isPauseLength(_ text: String) -> Bool {
        let rest = text.lowercased().hasPrefix("for ") ? text.dropFirst(4) : text[...]
        guard let first = rest.first(where: { !Mark.isSpace($0) }) else { return text.isEmpty }
        return Clock.digit(first) != nil
    }

    private static func firstWord(of text: String) -> (head: String, tail: String) {
        let chars = Array(text)
        guard let gap = chars.firstIndex(where: Mark.isGap) else { return (text, "") }
        return (String(chars[..<gap]), String(Mark.trimmed(chars[gap...])))
    }

    /// "쉼2초" 에서 "2초". 쉼 바로 뒤가 숫자가 아니면 nil.
    private static func gluedPause(_ word: String) -> String? {
        guard let name = pauseWords.first(where: { word.lowercased().hasPrefix($0) }) else { return nil }
        let tail = word.dropFirst(name.count)
        guard let next = tail.first, Clock.digit(next) != nil else { return nil }
        return String(tail)
    }

    // MARK: 읽을 말 조각

    private struct Glyph {
        var ch: Character
        /// 역빗금으로 지킨 글자. 별이나 빗금이어도 표시로 보지 않는다.
        var kept: Bool
        var strong = false
    }

    /// 읽을 말 한 줄을 보통 글, 강조, 숨표 조각으로 나눈다. 빈 줄이면 빈 배열.
    static func spans(_ chars: [Character]) -> [Span] {
        guard !chars.isEmpty else { return [] }

        // 1) \* 와 \/ 는 그 글자 그대로.
        var glyphs: [Glyph] = []
        glyphs.reserveCapacity(chars.count)
        var i = 0
        while i < chars.count {
            if chars[i] == "\\", i + 1 < chars.count, Mark.isStar(chars[i + 1]) || chars[i + 1] == "/" {
                glyphs.append(Glyph(ch: chars[i + 1], kept: true))
                i += 2
            } else {
                glyphs.append(Glyph(ch: chars[i], kept: false))
                i += 1
            }
        }

        // 2) 별 사이가 강조. 붙어 있는 별(**)은 한 묶음으로 본다. 짝이 없거나 사이가 비면 별은 그냥 글자다.
        var runs: [Range<Int>] = []
        i = 0
        while i < glyphs.count {
            guard !glyphs[i].kept, Mark.isStar(glyphs[i].ch) else { i += 1; continue }
            var j = i
            while j < glyphs.count, !glyphs[j].kept, Mark.isStar(glyphs[j].ch) { j += 1 }
            runs.append(i..<j)
            i = j
        }
        var hidden = [Bool](repeating: false, count: glyphs.count)
        var r = 0
        while r + 1 < runs.count {
            let inner = runs[r].upperBound..<runs[r + 1].lowerBound
            if glyphs[inner].contains(where: { !Mark.isSpace($0.ch) }) {
                for k in runs[r] { hidden[k] = true }
                for k in runs[r + 1] { hidden[k] = true }
                for k in inner { glyphs[k].strong = true }
                r += 2
            } else {
                r += 1
            }
        }
        var visible: [Glyph] = []
        visible.reserveCapacity(glyphs.count)
        for k in glyphs.indices where !hidden[k] { visible.append(glyphs[k]) }

        // 3) 앞뒤가 빈칸인 빗금, 또는 빈칸 뒤 줄 끝의 빗금이 숨표. 숨표 양옆 빈칸은 하나씩만 남긴다.
        var pieces: [(ch: Character, strong: Bool)?] = []   // nil 은 숨표
        pieces.reserveCapacity(visible.count)
        var k = 0
        while k < visible.count {
            let glyph = visible[k]
            let isBreath = glyph.ch == "/" && !glyph.kept
                && k > 0 && Mark.isGap(visible[k - 1].ch)
                && (k + 1 == visible.count || Mark.isGap(visible[k + 1].ch))
            guard isBreath else {
                pieces.append((glyph.ch, glyph.strong))
                k += 1
                continue
            }
            while let last = pieces.last, let piece = last, Mark.isSpace(piece.ch) { pieces.removeLast() }
            pieces.append((" ", visible[k - 1].strong))
            pieces.append(nil)
            var j = k + 1
            while j < visible.count, Mark.isSpace(visible[j].ch) { j += 1 }
            if j > k + 1 { pieces.append((" ", visible[k + 1].strong)) }
            k = j
        }

        // 4) 같은 종류끼리 이어 붙인다.
        var out: [Span] = []
        for piece in pieces {
            guard let piece else {
                out.append(Span(.breath))
                continue
            }
            let kind: Span.Kind = piece.strong ? .emphasis : .plain
            if let last = out.last, last.kind == kind {
                out[out.count - 1].text.append(piece.ch)
            } else {
                out.append(Span(kind, String(piece.ch)))
            }
        }
        return out
    }

    // MARK: 알림 글

    enum Warning {
        static var unreadable: String { tr("파일의 글자를 읽지 못했습니다. UTF-8로 저장해 주세요.") }
        static var noCues: String { tr("읽을 큐가 없습니다.") }
        static func unknownKey(_ key: String) -> String { tr("알 수 없는 설정: @%1", key) }
        static func badValue(_ key: String, _ value: String) -> String { tr("@%1 값을 읽지 못했습니다: %2", key, value) }
        static func longCue(number: Int, count: Int) -> String { tr("큐 %1번이 깁니다 (%2자). 빈 줄로 나누면 읽기 쉽습니다.", number, count) }
    }

    // MARK: 대본 쌓기

    /// 줄을 차례로 받아 큐와 섹션을 쌓는다.
    private struct Builder {
        var title: String?
        var charsPerMinute: Int?
        var targetSeconds: Int?
        var sections: [Section] = []
        var cues: [Cue] = []
        var warnings: [String] = []
        var warned: Set<String> = []
        /// 아직 닫지 않은 큐의 줄.
        var open: [Line] = []

        /// 빈 줄이 아닌 한 줄을 읽는다. 줄은 이미 앞뒤 빈칸을 뗀 것이다.
        mutating func read(_ line: [Character]) {
            let first = line[0]

            // 맨 앞 역빗금: 줄 전체가 읽을 말. 바로 뒤가 * 나 / 이면 그 글자를 지키는 역빗금이라 그대로 둔다.
            if first == "\\" {
                let guardsNext = line.count > 1 && (Mark.isStar(line[1]) || line[1] == "/")
                addSpoken(guardsNext ? line : Mark.trimmed(line.dropFirst()))
                return
            }
            // 주석: 없는 줄로 친다. 큐를 나누지도 않는다.
            if first == "/", line.count > 1, line[1] == "/" { return }
            // 설정: 어디에 있어도 되고 큐를 나누지 않는다.
            if Mark.isAt(first), let (key, value) = ScriptParser.metadata(line) {
                apply(key: key, value: value)
                return
            }
            // 섹션 제목: # 뒤에 빈칸이 있어야 한다. #해시 는 읽을 말, # 만 있으면 없는 줄.
            if Mark.isHash(first) {
                var i = 0
                while i < line.count, Mark.isHash(line[i]) { i += 1 }
                if i == line.count { return }
                if Mark.isGap(line[i]) {
                    closeCue()
                    sections.append(Section(title: String(Mark.trimmed(line[i...])), firstCue: cues.count))
                    return
                }
            }
            // 지시: [ 로 시작하고 같은 줄에 ] 가 있다.
            if Mark.isOpenBracket(first), let close = ScriptParser.closing(in: line, open: Mark.isOpenBracket, close: Mark.isCloseBracket) {
                let inside = String(Mark.trimmed(line[1..<close]))
                let rest = String(Mark.trimmed(line[(close + 1)...]))
                add(ScriptParser.direction(inside: inside, rest: rest))
                return
            }
            // 연기 메모: ( 로 시작하고 같은 줄에 ) 가 있다. 뒤에 글이 있으면 읽을 말이다.
            if Mark.isOpenParen(first), let close = ScriptParser.closing(in: line, open: Mark.isOpenParen, close: Mark.isCloseParen) {
                let inside = String(Mark.trimmed(line[1..<close]))
                if !inside.isEmpty { add(.note(inside)) }
                addSpoken(Mark.trimmed(line[(close + 1)...]))
                return
            }
            addSpoken(line)
        }

        mutating func add(_ line: Line) { open.append(line) }

        mutating func addSpoken(_ chars: [Character]) {
            let spans = ScriptParser.spans(chars)
            if !spans.isEmpty { add(.spoken(spans)) }
        }

        /// 빈 줄이나 섹션 제목을 만났다. 쌓인 줄이 있으면 큐 하나로 닫는다.
        mutating func closeCue() {
            guard !open.isEmpty else { return }
            let cue = Cue(id: cues.count, section: sections.isEmpty ? nil : sections.count - 1, lines: open)
            cues.append(cue)
            open.removeAll()
            let spoken = cue.spokenText
            let count = spoken.count
            let limit = Pacing.isSyllabic(spoken) ? ScriptParser.longCueLimit : ScriptParser.longLatinCueLimit
            if count > limit { warn(Warning.longCue(number: cue.id + 1, count: count)) }
        }

        mutating func apply(key: String, value: String) {
            switch key.lowercased() {
            case "제목", "title", "タイトル", "标题":
                if !value.isEmpty { title = value }
            case "속도", "speed", "速度":
                if let number = Clock.firstNumber(in: value) {
                    charsPerMinute = Int(min(max(number.rounded(), 180), 400))
                } else {
                    warn(Warning.badValue(key, value))
                }
            case "목표", "target", "目標", "目标":
                if let seconds = Clock.target(value) {
                    targetSeconds = seconds > 0 ? seconds : nil
                } else {
                    warn(Warning.badValue(key, value))
                }
            default:
                warn(Warning.unknownKey(key))
            }
        }

        /// 같은 알림은 한 번만 적는다.
        mutating func warn(_ text: String) {
            if warned.insert(text).inserted { warnings.append(text) }
        }

        mutating func finish(fileTitle: String) -> Script {
            closeCue()
            if cues.isEmpty { warn(Warning.noCues) }
            return Script(title: title ?? fileTitle, charsPerMinute: charsPerMinute, targetSeconds: targetSeconds,
                          sections: sections, cues: cues, warnings: warnings)
        }
    }
}

// MARK: 표시 글자

/// 줄의 뜻을 정하는 글자들. 전각 글자(［ （ ＃ ＊ ＠ ：)도 같은 표시로 본다.
enum Mark {
    /// 빈칸이거나, 눈에 보이지 않는 글자(폭 없는 빈칸 U+200B, 파일 표시 U+FEFF, 한글 채움 U+3164 등).
    static func isSpaceScalar(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isWhitespace || scalar.properties.isDefaultIgnorableCodePoint
    }
    /// 줄 앞뒤에서 떼어 낼 글자. 이것만 있는 줄은 빈 줄이다.
    static func isSpace(_ ch: Character) -> Bool { ch.unicodeScalars.allSatisfy(isSpaceScalar) }
    /// 눈에 보이는 빈칸. 낱말을 나누고, "# " 와 " / " 의 빈칸이 된다.
    static func isGap(_ ch: Character) -> Bool { isSpace(ch) && ch.unicodeScalars.contains { $0.properties.isWhitespace } }
    static func isOpenBracket(_ ch: Character) -> Bool { ch == "[" || ch == "［" || ch == "【" }
    static func isCloseBracket(_ ch: Character) -> Bool { ch == "]" || ch == "］" || ch == "】" }
    static func isOpenParen(_ ch: Character) -> Bool { ch == "(" || ch == "（" }
    static func isCloseParen(_ ch: Character) -> Bool { ch == ")" || ch == "）" }
    static func isHash(_ ch: Character) -> Bool { ch == "#" || ch == "＃" }
    static func isStar(_ ch: Character) -> Bool { ch == "*" || ch == "＊" }
    static func isAt(_ ch: Character) -> Bool { ch == "@" || ch == "＠" }
    static func isColon(_ ch: Character) -> Bool { ch == ":" || ch == "：" }

    /// 앞뒤 빈칸을 뗀다.
    static func trimmed(_ chars: ArraySlice<Character>) -> [Character] {
        var low = chars.startIndex
        var high = chars.endIndex
        while low < high, isSpace(chars[low]) { low += 1 }
        while high > low, isSpace(chars[high - 1]) { high -= 1 }
        return Array(chars[low..<high])
    }
}

// MARK: 시간 읽기

/// "2초", "1분 30초", "3:00" 같은 글에서 초를 읽는다.
enum Clock {
    /// 숫자 글자면 그 값. 전각 숫자(０-９)도 읽는다.
    static func digit(_ ch: Character) -> Int? {
        guard ch.unicodeScalars.count == 1, let value = ch.unicodeScalars.first?.value else { return nil }
        switch value {
        case 0x30...0x39: return Int(value - 0x30)
        case 0xFF10...0xFF19: return Int(value - 0xFF10)
        default: return nil
        }
    }

    /// 글에서 처음 나오는 수.
    static func firstNumber(in text: String) -> Double? {
        var reader = Reader(text)
        return reader.nextNumber()
    }

    /// 처음 나오는 수와 단위를 초로 바꾼다. "2초" 2, "1.5" 1.5, "1분 30초" 90. 수가 없으면 nil.
    static func seconds(in text: String) -> Double? {
        var reader = Reader(text)
        guard var value = reader.nextNumber() else { return nil }
        var total = 0.0
        while true {
            let unit = reader.unit()
            total += value * (unit ?? 1)
            // 초까지 읽었으면 끝. 시간이나 분 뒤에는 더 작은 단위가 이어질 수 있다.
            guard let unit, unit > 1, let next = reader.numberHere() else { break }
            value = next
        }
        return total
    }

    /// @목표 의 값. "3분", "90초", "2분 30초", "3:00", 숫자만 쓰면 초. 못 읽으면 nil.
    static func target(_ value: String) -> Int? {
        let longest = 359_999.0   // 99시간 59분 59초
        let chars = Array(value)
        // 처음 나오는 수가 "3:00" 이나 "1:02:03" 모양이면 시계처럼 읽는다.
        if var i = chars.firstIndex(where: { digit($0) != nil }) {
            var parts: [Double] = []
            while parts.count < 3 {
                var number = 0.0
                while i < chars.count, let d = digit(chars[i]) {
                    number = min(number * 10 + Double(d), 1e12)
                    i += 1
                }
                parts.append(number)
                guard i + 1 < chars.count, Mark.isColon(chars[i]), digit(chars[i + 1]) != nil else { break }
                i += 1
            }
            if parts.count > 1 { return Int(min(parts.reduce(0) { $0 * 60 + $1 }, longest)) }
        }
        guard let total = seconds(in: value) else { return nil }
        return Int(min(max(total.rounded(), 0), longest))
    }

    /// 글을 앞에서부터 읽어 가는 자리.
    private struct Reader {
        /// 숫자에 바로 붙여 쓰는 단위(한국어, 일본어, 중국어).
        private static let wordUnits: [(String, Double)] = [
            ("시간", 3600), ("時間", 3600), ("小时", 3600), ("分钟", 60), ("秒钟", 1), ("분", 60), ("分", 60), ("초", 1), ("秒", 1),
        ]
        let chars: [Character]
        var at = 0

        init(_ text: String) { chars = Array(text) }

        /// 지금 자리부터 찾아서 처음 나오는 수.
        mutating func nextNumber() -> Double? {
            while at < chars.count, Clock.digit(chars[at]) == nil { at += 1 }
            return readNumber()
        }

        /// 빈칸만 건너뛰고 바로 수가 나올 때만.
        mutating func numberHere() -> Double? {
            var i = at
            while i < chars.count, Mark.isSpace(chars[i]) { i += 1 }
            guard i < chars.count, Clock.digit(chars[i]) != nil else { return nil }
            at = i
            return readNumber()
        }

        private mutating func readNumber() -> Double? {
            guard at < chars.count, Clock.digit(chars[at]) != nil else { return nil }
            var value = 0.0
            while at < chars.count, let d = Clock.digit(chars[at]) {
                value = min(value * 10 + Double(d), 1e12)
                at += 1
            }
            if at + 1 < chars.count, chars[at] == ".", Clock.digit(chars[at + 1]) != nil {
                at += 1
                var scale = 0.1
                while at < chars.count, let d = Clock.digit(chars[at]) {
                    value += Double(d) * scale
                    scale /= 10
                    at += 1
                }
            }
            return value
        }

        /// 수 바로 뒤의 단위를 읽어 초로 바꾸는 곱수를 준다. 단위가 없으면 nil(자리는 그대로).
        mutating func unit() -> Double? {
            var i = at
            while i < chars.count, Mark.isSpace(chars[i]) { i += 1 }
            guard i < chars.count else { return nil }
            // 긴 말이 먼저다. "分" 이 "分钟" 보다 앞에 있으면 "钟" 이 남아 뒤의 초를 못 읽는다.
            for (name, factor) in Self.wordUnits where chars[i...].starts(with: name) {
                at = i + name.count
                return factor
            }
            var word = ""
            var j = i
            while j < chars.count, chars[j].isASCII, chars[j].isLetter {
                word.append(contentsOf: chars[j].lowercased())
                j += 1
            }
            switch word {
            case "h", "hr", "hrs", "hour", "hours": at = j; return 3600
            case "m", "min", "mins", "minute", "minutes": at = j; return 60
            case "s", "sec", "secs", "second", "seconds": at = j; return 1
            default: return nil
            }
        }
    }
}
