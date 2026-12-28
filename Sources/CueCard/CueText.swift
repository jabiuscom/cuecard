import SwiftUI
import AppKit
import CueCore

// 대본 글자는 SwiftUI Text 대신 AppKit으로 직접 그린다.
// 한국어를 낱말 단위로 줄바꿈하려면 문단 모양(lineBreakStrategy)을 직접 정해야 하기 때문이다.

/// 글자를 그리는 뷰. 고를 수 없고, 커서 모양을 바꾸지 않고, 글자 위를 끌면 창이 움직인다.
struct CueText: NSViewRepresentable {
    let text: NSAttributedString
    /// 한 줄의 높이. 모든 줄이 이 높이로 고르게 놓인다(문단 모양에 같은 값이 들어 있다).
    let lineHeight: CGFloat
    /// 0이면 줄 수 제한이 없다. 넘치면 마지막 줄 끝을 …로 줄인다.
    var maxLines = 0
    /// true 면 주어진 너비를 다 차지한다(가운데 맞춤 글에 쓴다).
    var fill = false
    /// true 면 주어진 높이에 들어가는 줄까지만 보이고 끝을 …로 줄인다(카드에 다 안 들어가는 긴 큐에 쓴다).
    var shrinks = false

    func makeNSView(context: Context) -> CueTextView { CueTextView() }

    func updateNSView(_ view: CueTextView, context: Context) {
        view.set(text: text, maxLines: maxLines, fitLineHeight: shrinks ? lineHeight : 0)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: CueTextView, context: Context) -> CGSize? {
        var size = CueText.measure(text, width: proposal.width, lineHeight: lineHeight, maxLines: maxLines, fill: fill)
        if shrinks, let room = proposal.height, room < size.height {
            size.height = CueText.lines(in: room, lineHeight: lineHeight) * lineHeight
        }
        return size
    }

    /// 이 높이에 온전히 들어가는 줄 수. 적어도 한 줄.
    static func lines(in height: CGFloat, lineHeight: CGFloat) -> CGFloat {
        max(1, ((height + 0.5) / max(lineHeight, 1)).rounded(.down))
    }

    /// 재는 데만 쓰는 줄 배치 묶음. 화면 일은 모두 메인 스레드에서 하므로 하나를 돌려 쓴다.
    @MainActor private static let ruler = TextLayout()

    /// 이 너비에서 글이 차지하는 크기.
    @MainActor static func measure(_ text: NSAttributedString, width: CGFloat?, lineHeight: CGFloat, maxLines: Int = 0, fill: Bool = false) -> CGSize {
        let limit: CGFloat
        if let width, width.isFinite { limit = max(width, 1) } else { limit = TextLayout.unlimited }
        let used = ruler.layout(text, width: limit, maxLines: maxLines)
        let lines = max(1, Int((used.height / max(lineHeight, 1)).rounded()))
        let w = fill && limit < TextLayout.unlimited ? limit : min(ceil(used.width), limit)
        return CGSize(width: w, height: ceil(CGFloat(lines) * lineHeight))
    }
}

/// TextKit 으로 줄을 나눈다. 재는 쪽과 그리는 쪽이 같은 계산을 쓰므로 크기와 그림이 어긋나지 않는다.
@MainActor final class TextLayout {
    /// 너비 제한이 없을 때 쓰는 값.
    static let unlimited: CGFloat = 100_000

    let storage = NSTextStorage()
    let manager = NSLayoutManager()
    let container = NSTextContainer(size: .zero)

    init() {
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
    }

    /// 글을 이 너비에 앉히고 차지한 크기를 돌려준다.
    @discardableResult
    func layout(_ text: NSAttributedString, width: CGFloat, maxLines: Int) -> CGSize {
        if !storage.isEqual(to: text) { storage.setAttributedString(text) }
        container.maximumNumberOfLines = maxLines
        container.lineBreakMode = maxLines > 0 ? .byTruncatingTail : .byWordWrapping
        container.size = CGSize(width: width, height: 1_000_000)
        manager.ensureLayout(for: container)
        return manager.usedRect(for: container).size
    }

    /// 앉힌 글을 그린다. 글자가 줄 높이의 가운데에 오도록 위로 조금 올린다.
    func draw() {
        let range = manager.glyphRange(for: container)
        guard range.length > 0 else { return }
        // 줄 높이를 늘리면 글자가 줄 아래쪽에 붙는다. 첫 줄에서 얼마나 내려가 있는지 재서 그만큼 올린다.
        let line = manager.lineFragmentRect(forGlyphAt: range.location, effectiveRange: nil)
        let baseline = line.minY + manager.location(forGlyphAt: range.location).y
        let font = (storage.attribute(.font, at: 0, effectiveRange: nil) as? NSFont) ?? .systemFont(ofSize: 13)
        let centered = line.minY + (line.height - (font.ascender - font.descender)) / 2 + font.ascender
        manager.drawGlyphs(forGlyphRange: range, at: CGPoint(x: 0, y: (centered - baseline).rounded()))
    }
}

/// CueText 가 쓰는 AppKit 뷰.
final class CueTextView: NSView {
    private var text = NSAttributedString()
    private var maxLines = 0
    /// 0보다 크면 뷰 높이에 들어가는 줄까지만 그린다. 값은 한 줄의 높이.
    private var fitLineHeight: CGFloat = 0
    private let layout = TextLayout()

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    /// 글자 위를 눌러 끌어도 카드가 움직인다.
    override var mouseDownCanMoveWindow: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    /// 커서 모양을 바꾸지 않는다. 녹화에는 커서가 찍히기 때문이다.
    override func resetCursorRects() {}

    func set(text: NSAttributedString, maxLines: Int, fitLineHeight: CGFloat) {
        guard !text.isEqual(to: self.text) || maxLines != self.maxLines || fitLineHeight != self.fitLineHeight else { return }
        self.text = text
        self.maxLines = maxLines
        self.fitLineHeight = fitLineHeight
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        if changed { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard text.length > 0, bounds.width > 0 else { return }
        let limit = fitLineHeight > 0 ? Int(CueText.lines(in: bounds.height, lineHeight: fitLineHeight)) : maxLines
        layout.layout(text, width: bounds.width, maxLines: limit)
        layout.draw()
    }
}

/// 큐 글자의 크기와 색을 한곳에서 정한다.
struct CueStyle {
    /// 읽을 말 글자 크기.
    var size: CGFloat
    /// 흐리게 보이는 정도. 지금 큐는 1, 다음 큐 미리보기는 0.5.
    var dim: CGFloat = 1

    var spokenLineHeight: CGFloat { (size * 1.4).rounded() }
    var directionSize: CGFloat { max(12, size * 0.74) }
    var directionLineHeight: CGFloat { (directionSize * 1.35).rounded() }
    var noteSize: CGFloat { max(11, size * 0.6) }
    var noteLineHeight: CGFloat { (noteSize * 1.35).rounded() }
    /// 지시 꼬리표 글자 크기. 지시 글자를 따라 커지고, 지금 큐에서는 15 아래로 내려가지 않는다. 지시 글자보다 크지는 않다.
    var chipSize: CGFloat { min(directionSize, max(dim < 1 ? 10 : 15, directionSize * 0.68)) }

    // MARK: 글 만들기

    /// 읽을 말. 강조는 청록 굵은 글씨, 숨표는 흐린 빗금.
    func spoken(_ spans: [Span]) -> NSAttributedString {
        let base = NSFont.systemFont(ofSize: size, weight: .semibold)
        let strong = NSFont.systemFont(ofSize: size, weight: .bold)
        let light = NSFont.systemFont(ofSize: size, weight: .regular)
        let lineHeight = spokenLineHeight
        let textColor = NSColor(Theme.text).withAlphaComponent(dim)
        let accent = NSColor(Theme.accent).withAlphaComponent(dim)
        let faint = NSColor(Theme.text).withAlphaComponent(0.32 * dim)
        let out = NSMutableAttributedString()
        // 숨표 앞뒤 빈칸은 대본에 어떻게 적혔든 한 칸씩으로 맞춘다.
        var afterBreath = false
        for span in spans {
            switch span.kind {
            case .breath:
                while out.string.hasSuffix(" ") { out.deleteCharacters(in: NSRange(location: out.length - 1, length: 1)) }
                out.append(Self.piece(out.length == 0 ? "/" : " /", font: light, color: faint, lineHeight: lineHeight))
                afterBreath = true
            case .plain, .emphasis:
                var t = span.text
                if afterBreath { t = " " + t.drop(while: { $0 == " " }); afterBreath = false }
                guard !t.isEmpty else { continue }
                let emphasis = span.kind == .emphasis
                out.append(Self.piece(Self.keepSlashWords(t), font: emphasis ? strong : base, color: emphasis ? accent : textColor, lineHeight: lineHeight))
            }
        }
        return out
    }

    /// 지시 글. 꼬리표와 같은 색, 보통 굵기.
    func direction(_ text: String, color: Color) -> NSAttributedString {
        Self.piece(text, font: .systemFont(ofSize: directionSize, weight: .regular), color: NSColor(color).withAlphaComponent(dim), lineHeight: directionLineHeight)
    }

    /// 연기 메모. 괄호에 넣어 작고 흐리게.
    func note(_ text: String) -> NSAttributedString {
        Self.piece("(" + text + ")", font: .systemFont(ofSize: noteSize, weight: .regular), color: NSColor.white.withAlphaComponent(0.56 * dim), lineHeight: noteLineHeight)
    }

    /// 안내 글처럼 한 가지 모양으로 된 글.
    static func plain(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor, lineHeight: CGFloat, centered: Bool = false) -> NSAttributedString {
        piece(text, font: .systemFont(ofSize: size, weight: weight), color: color, lineHeight: lineHeight, centered: centered)
    }

    /// "TCP/IP", "24/7" 처럼 글자 사이에 낀 빗금 뒤에서는 줄이 갈리지 않게 보이지 않는 이음표를 넣는다.
    private static func keepSlashWords(_ text: String) -> String {
        guard text.contains("/") else { return text }
        let chars = Array(text)
        var out = ""
        for (i, c) in chars.enumerated() {
            out.append(c)
            if c == "/", i > 0, i + 1 < chars.count, chars[i - 1].isLetter || chars[i - 1].isNumber, chars[i + 1].isLetter || chars[i + 1].isNumber {
                out.append("\u{2060}")
            }
        }
        return out
    }

    private static func piece(_ text: String, font: NSFont, color: NSColor, lineHeight: CGFloat, centered: Bool = false) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineBreakStrategy = [.hangulWordPriority, .pushOut]      // 한글은 낱말 사이에서만 줄을 바꾼다
        paragraph.minimumLineHeight = lineHeight
        paragraph.maximumLineHeight = lineHeight
        paragraph.alignment = centered ? .center : .left
        paragraph.hyphenationFactor = 0
        return NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
    }
}

/// 여러 줄로 넘어갈 수 있는 안내 글. 한국어를 낱말 단위로 줄바꿈한다.
struct WrapText: View {
    let text: String
    var size: CGFloat = 13
    var weight: NSFont.Weight = .regular
    var color: Color = Theme.text2
    var centered = false

    init(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular, color: Color = Theme.text2, centered: Bool = false) {
        self.text = text; self.size = size; self.weight = weight; self.color = color; self.centered = centered
    }

    var body: some View {
        let lineHeight = (size * 1.4).rounded()
        CueText(text: CueStyle.plain(text, size: size, weight: weight, color: NSColor(color), lineHeight: lineHeight, centered: centered), lineHeight: lineHeight, fill: centered)
            .accessibilityLabel(text)
    }
}
