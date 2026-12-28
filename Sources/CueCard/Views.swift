import SwiftUI
import AppKit
import CueCore

// 카드 화면. 위에서 아래로: 섹션 이름, 지금 큐, 다음 큐, 알림, 상태 줄, 단추 줄.
// 카드는 내용에 맞는 높이를 스스로 정한다. 너비만 주고 높이를 물으면 그 높이를 답하고, 창 쪽이 거기에 창을 맞춘다.
// 읽을 말이 주인공이다. 다른 것은 모두 작고 흐리게 둔다.

/// 카드 전체. 주어진 너비를 채우고 높이는 내용에 맞춘다.
struct RootView: View {
    @EnvironmentObject var s: AppState
    /// 그림으로 찍어 볼 때만 쓰는 높이 한계. 보통은 s.maxCardHeight 를 쓴다.
    var maxHeightOverride: CGFloat? = nil

    var body: some View {
        NaturalHeight {
            content
        }
        .id(s.language)                 // 언어가 바뀌면 모든 글을 새로 그린다
        .environment(\.colorScheme, .dark)
        .tint(Theme.accent)
    }

    @ViewBuilder private var content: some View {
        switch s.checkMode {
        case .tool(let rgb, _):
            // 기계 점검: 색만 가득 칠한다. 글자는 하나도 그리지 않는다.
            Theme.rgb(rgb).frame(maxWidth: .infinity, minHeight: 160)
        case .human(let endsAt):
            HumanCheckCard(endsAt: endsAt)
        case .off:
            CardView(maxHeight: maxHeightOverride ?? s.maxCardHeight)
        }
    }

    /// 이 너비에서 카드가 가질 높이. 그림으로 찍을 때처럼 창 없이 높이만 알고 싶을 때 쓴다.
    @MainActor static func fittedHeight(width: CGFloat, state: AppState, maxHeight: CGFloat? = nil) -> CGFloat {
        let host = NSHostingController(rootView: RootView(maxHeightOverride: maxHeight).environmentObject(state))
        return ceil(host.sizeThatFits(in: CGSize(width: width, height: 10_000)).height)
    }
}

// MARK: 평소의 카드

/// 평소의 카드: 대본(또는 덮개 화면), 알림, 상태 줄, 단추 줄.
private struct CardView: View {
    @EnvironmentObject var s: AppState
    let maxHeight: CGFloat

    var body: some View {
        CardStack(spacing: 10, maxHeight: maxHeight.rounded(.down) - 24) {
            main
            if let message = s.message { MessageLine(text: message) }
            StatusStrip()
            if !s.locked { ControlRow() }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .background(Theme.bg.opacity(s.opacity), in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }

    @ViewBuilder private var main: some View {
        if s.overlay != .none, !(s.scriptBlanked && s.overlay == .sections) {
            OverlayHost().stretch()
        } else if s.scriptBlanked {
            BlankedNotice()
        } else if !s.hasScript {
            EmptyState()
        } else if s.isAtEnd {
            EndCard()
        } else if let cue = s.currentCue {
            if s.isFirstCueOfSection, let title = s.sectionTitle { SectionLabel(title: title) }
            CueFit(cue: cue, fontSize: CGFloat(s.fontSize)).stretch().gap(8)
            if !s.upcomingCues.isEmpty { Upcoming(cues: s.upcomingCues, fontSize: CGFloat(s.fontSize)).gap(12) }
        }
    }
}

/// 섹션의 첫 큐 위에 붙는 섹션 이름.
private struct SectionLabel: View {
    let title: String
    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent).lineLimit(1).layoutPriority(1)
            Rectangle().fill(Theme.accent.opacity(0.35)).frame(minWidth: 12).frame(height: 1)
        }
    }
}

/// 지금 큐. 카드에 다 안 들어가면 글자를 네 단계로 줄이고, 그래도 넘치면 들어가는 줄까지만 보이고 '긴 큐' 표시를 단다.
private struct CueFit: View {
    let cue: Cue
    let fontSize: CGFloat

    var body: some View {
        ViewThatFits(in: .vertical) {
            CueBody(cue: cue, style: CueStyle(size: fontSize))
            CueBody(cue: cue, style: CueStyle(size: fontSize * 0.85))
            CueBody(cue: cue, style: CueStyle(size: fontSize * 0.72))
            CueBody(cue: cue, style: CueStyle(size: fontSize * 0.6))
            VStack(alignment: .trailing, spacing: 2) {
                TopClip { CueBody(cue: cue, style: CueStyle(size: fontSize * 0.6), shrinks: true) }
                    .clipped()
                Text(tr("긴 큐"))
                    .font(.system(size: 10, weight: .bold)).foregroundStyle(Color.black)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(Theme.warn, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
            }
        }
    }
}

/// 큐 하나. 읽을 말, 지시, 메모를 쓴 차례대로 그린다.
struct CueBody: View {
    let cue: Cue
    let style: CueStyle
    /// 0이 아니면 글을 이 줄 수까지만 보인다(다음 큐 미리보기).
    var lineLimit = 0
    /// true 면 주어진 높이에 맞춰 글을 줄 단위로 줄인다(가장 작게 줄여도 넘치는 긴 큐).
    var shrinks = false

    var body: some View {
        let lines = lineLimit > 0 ? Array(cue.lines.prefix(lineLimit)) : cue.lines
        let perLine = lineLimit > 0 ? max(1, lineLimit - lines.count + 1) : 0
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                row(line, maxLines: perLine).padding(.top, i == 0 ? 0 : gap(lines[i - 1], line))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func row(_ line: Line, maxLines: Int) -> some View {
        switch line {
        case .spoken(let spans):
            CueText(text: style.spoken(spans), lineHeight: style.spokenLineHeight, maxLines: maxLines, shrinks: shrinks)
        case .direction(let tag, let text, let pause):
            DirectionRow(tag: tag, text: text, pause: pause, style: style, maxLines: maxLines, shrinks: shrinks)
        case .note(let text):
            CueText(text: style.note(text), lineHeight: style.noteLineHeight, maxLines: maxLines, shrinks: shrinks)
        }
    }

    /// 줄 사이 틈. 읽을 말끼리는 붙이고, 종류가 바뀌면 조금 띈다.
    private func gap(_ a: Line, _ b: Line) -> CGFloat {
        if case .spoken = a, case .spoken = b { return style.size * 0.16 }
        if case .direction = a, case .direction = b { return style.size * 0.12 }
        if case .note = a { return style.size * 0.04 }
        return style.size * 0.2
    }
}

/// 지시 한 줄: 왼쪽 세로 막대, 색 꼬리표, 지시 글. 읽을 말과 색뿐 아니라 모양으로도 다르다.
private struct DirectionRow: View {
    let tag: String
    let text: String
    let pause: Double?
    let style: CueStyle
    var maxLines = 0
    var shrinks = false

    var body: some View {
        let color = Theme.direction(tag: tag, isPause: pause != nil)
        HStack(alignment: .top, spacing: style.chipSize * 0.6) {
            if !pauseOnly {
                Text(chip)
                    .font(.system(size: style.chipSize, weight: .bold)).foregroundStyle(Color.black)
                    .lineLimit(1)
                    .padding(.horizontal, style.chipSize * 0.46).padding(.vertical, 2)
                    .background(color, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .fixedSize()
                    .frame(minHeight: style.directionLineHeight)
                    .opacity(style.dim)
            }
            if !words.isEmpty {
                CueText(text: style.direction(words, color: color), lineHeight: style.directionLineHeight, maxLines: maxLines, shrinks: shrinks)
            }
        }
        .padding(.leading, 3 + style.chipSize * 0.6)
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 3).opacity(style.dim)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("지시 %1 %2", label, text))
    }

    /// 쉼만 있는 줄. 작은 꼬리표 대신 지시 글자 크기로 크게 적는다.
    private var pauseOnly: Bool { pause != nil && text.isEmpty }
    /// 긴 꼬리표는 잘리거나 글을 밀어내므로, '지시' 꼬리표를 달고 글 앞에 이어 적는다.
    private var longTag: Bool { pause == nil && tag.count > 8 }
    private var chip: String { longTag ? tr("지시") : label }
    private var words: String {
        if pauseOnly { return label }
        return longTag ? (text.isEmpty ? tag : tag + " · " + text) : text
    }

    /// 꼬리표 글자. 꼬리표가 없으면 '지시', 쉼이면 '쉼 2초'.
    private var label: String {
        if let pause { return tr("쉼 %1", Format.seconds(pause)) }
        return tag.isEmpty ? tr("지시") : tag
    }
}

/// 다음 큐 미리보기. 작고 흐리게, 큐마다 두 줄까지만.
private struct Upcoming: View {
    let cues: [Cue]
    let fontSize: CGFloat

    var body: some View {
        let style = CueStyle(size: fontSize * 0.62, dim: 0.5)
        VStack(alignment: .leading, spacing: 9) {
            Rectangle().fill(Theme.line).frame(height: 1)
            HStack(alignment: .top, spacing: 10) {
                Text(tr("다음")).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.text3)
                    .frame(minHeight: firstLineHeight(style))
                VStack(alignment: .leading, spacing: style.size * 0.45) {
                    ForEach(cues) { cue in CueBody(cue: cue, style: style, lineLimit: 2) }
                }
            }
        }
    }
}

extension Upcoming {
    /// 첫 줄의 높이. '다음' 글자를 그 줄 가운데에 맞추는 데 쓴다.
    fileprivate func firstLineHeight(_ style: CueStyle) -> CGFloat {
        switch cues.first?.lines.first {
        case .direction?: return style.directionLineHeight
        case .note?: return style.noteLineHeight
        default: return style.spokenLineHeight
        }
    }
}

/// 마지막 큐 다음에 보이는 끝 카드.
private struct EndCard: View {
    @EnvironmentObject var s: AppState
    var body: some View {
        Text(tr("끝 · %1", Format.clock(s.elapsed(at: Date()))))
            .font(.system(size: CGFloat(s.fontSize) * 0.8, weight: .semibold)).monospacedDigit()
            .foregroundStyle(Theme.text2)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
    }
}

/// 대본이 없을 때.
private struct EmptyState: View {
    var body: some View {
        WrapText(tr("대본을 여기로 끌어다 놓거나 아래 '대본'을 누르세요"), size: 15, color: Theme.text2, centered: true)
            .padding(.vertical, 20)
    }
}

/// 녹화 숨김이 깨졌을 때 대본 대신 보이는 글.
private struct BlankedNotice: View {
    var body: some View {
        WrapText(tr("녹화에 보일 수 있어 대본을 가렸습니다"), size: 17, weight: .semibold, color: Theme.bad, centered: true)
            .padding(.vertical, 18)
    }
}

/// 잠깐 보이는 알림. 소리와 알림창 대신 쓴다.
private struct MessageLine: View {
    let text: String
    var body: some View {
        WrapText(text, size: 12, color: Theme.text)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .frame(maxWidth: .infinity)
    }
}

// MARK: 상태 줄

/// 맨 아래 상태 줄: 녹화 숨김 표시, 잠금·자동, 섹션, 몇 번째 큐, 시간.
private struct StatusStrip: View {
    @EnvironmentObject var s: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ProgressLine(fraction: progress)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { left(titleWidth: 120); Spacer(minLength: 12); right }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) { left(titleWidth: .infinity); Spacer(minLength: 0) }
                    HStack(spacing: 10) { right; Spacer(minLength: 0) }
                }
            }
            if !s.hotkeyFailures.isEmpty {
                WrapText(tr("단축키 등록 실패: %1", s.hotkeyFailures.map(\.label).joined(separator: ", ")), size: size, color: Theme.bad)
            }
        }
        .font(.system(size: size))
        .monospacedDigit()
        .foregroundStyle(Theme.text2)
    }

    /// 떨어져 앉아서도 읽히게 13 아래로는 내려가지 않고, 글자 크기 설정을 따라 커진다.
    private var size: CGFloat { max(13, CGFloat(s.fontSize) * 0.38) }

    /// 지나온 만큼. 끝 카드에서 가득 찬다.
    private var progress: Double {
        guard s.hasScript else { return 0 }
        return min(1, Double(s.index + 1) / Double(s.script.cues.count))
    }

    @ViewBuilder private func left(titleWidth: CGFloat) -> some View {
        ShieldBadge()
        if s.locked {
            HStack(spacing: 3) {
                Image(systemName: "lock.fill").font(.system(size: 9.5))
                Text(tr("잠금 %1", Hotkeys.rows.first { $0.command == .lock }?.keys ?? ""))
            }
            .foregroundStyle(Theme.text).fixedSize()
        }
        if s.autoOn {
            // 지시가 있는 큐에서는 저절로 넘어가지 않는다. 둘 다 기다리는 일이 없게 다르게 보인다.
            let waiting = s.currentCue?.waitsForPresenter ?? false
            Text(waiting ? tr("자동 · 눌러야 넘어감") : tr("자동")).fontWeight(.semibold)
                .foregroundStyle(waiting ? Theme.warn : Theme.accent).fixedSize()
        }
        switch s.voice {
        case .off: EmptyView()
        case .starting: Text(tr("음성 · 준비 중")).fontWeight(.semibold).foregroundStyle(Theme.warn).fixedSize()
        case .on(let waiting):
            Text(waiting ? tr("음성 · 다음 말을 하면 넘어감") : tr("음성 · 듣는 중")).fontWeight(.semibold)
                .foregroundStyle(waiting ? Theme.warn : Theme.accent).fixedSize()
        }
        if !s.scriptBlanked, let title = s.sectionTitle {
            Text(title).lineLimit(1).truncationMode(.tail).foregroundStyle(Theme.text2).frame(maxWidth: titleWidth, alignment: .leading)
        }
    }

    @ViewBuilder private var right: some View {
        if s.hasScript {
            Text(s.isAtEnd ? tr("끝") : "\(s.index + 1)/\(s.script.cues.count)").fixedSize()
            ElapsedText()
            if !s.isAtEnd, s.remainingEstimate >= 1 {
                Text(Format.about(s.remainingEstimate)).foregroundStyle(Theme.text2).fixedSize()
            }
        }
    }
}

/// 얇은 진행 막대. 상태 줄 위의 가름선을 겸한다.
private struct ProgressLine: View {
    let fraction: Double
    var body: some View {
        Rectangle().fill(Theme.line).frame(height: 2)
            .overlay(alignment: .leading) {
                Rectangle().fill(Theme.accent.opacity(0.75)).scaleEffect(x: max(0, min(1, fraction)), y: 1, anchor: .leading)
            }
            .clipShape(Capsule())
    }
}

/// 녹화 숨김 표시. 초록은 숨김 확인됨, 주황은 점검이 필요함, 빨강은 보일 수 있음.
private struct ShieldBadge: View {
    @EnvironmentObject var s: AppState

    var body: some View {
        let look = self.look
        HStack(spacing: 5) {
            Circle().fill(look.color).frame(width: 7, height: 7)
            Text(look.label).fontWeight(look.strong ? .semibold : .regular).foregroundStyle(look.strong ? look.color : Theme.text2).lineLimit(1)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    private var look: (color: Color, label: String, strong: Bool) {
        switch s.shield {
        case .ok where s.checkFailed: return (Theme.bad, tr("점검 실패 · 녹화에 보임"), true)
        case .ok: return s.stampCurrent ? (Theme.good, tr("녹화 숨김"), false) : (Theme.warn, tr("점검 필요"), true)
        case .unverified(let reason): return (Theme.warn, reason.isEmpty ? tr("확인 못 함") : reason, true)
        case .breach: return (Theme.bad, tr("녹화에 보일 수 있음"), true)
        }
    }
}

/// 지난 시간. 시계가 도는 동안에만 1초마다 다시 그린다.
private struct ElapsedText: View {
    @EnvironmentObject var s: AppState

    var body: some View {
        if let started = s.startedAt, s.finishedElapsed == nil {
            TimelineView(.periodic(from: started, by: 1)) { context in
                label(s.elapsed(at: max(context.date, started)) + 0.001, running: true)
            }
        } else {
            label(s.elapsed(at: Date()), running: s.finishedElapsed != nil)
        }
    }

    private func label(_ t: TimeInterval, running: Bool) -> some View {
        let over = s.script.targetSeconds.map { t > Double($0) } ?? false
        return Text(Format.clock(t)).foregroundStyle(over ? Theme.warn : running ? Theme.text : Theme.text2).fixedSize()
    }
}

// MARK: 단추 줄

/// 카드 안 단추. 잠금 중에는 그리지 않는다. 좁으면 다음 줄로 넘어간다.
private struct ControlRow: View {
    @EnvironmentObject var s: AppState

    var body: some View {
        FlowLayout(spacing: 4, lineSpacing: 4, balanced: true) {
            Button(tr("대본")) { toggle(.scripts) }.chip(active: s.overlay == .scripts)
            Button(tr("섹션")) { toggle(.sections) }.chip(active: s.overlay == .sections)
            Button(tr("◀ 이전")) { s.perform(.prev) }.chip()
            Button(tr("다음 ▶")) { s.perform(.next) }.chip(primary: true)
            Button(tr("처음")) { s.perform(.restart) }.chip()
            Button(tr("자동")) { s.perform(.auto) }.chip(active: s.autoOn)
            Button(tr("음성")) { s.perform(.voice) }.chip(active: s.voice != .off)
            Button(tr("가−")) { s.perform(.smaller) }.chip().accessibilityLabel(tr("글자 작게"))
            Button(tr("가+")) { s.perform(.bigger) }.chip().accessibilityLabel(tr("글자 크게"))
            Button(tr("설정")) { toggle(.settings) }.chip(active: s.overlay == .settings)
            Button(tr("점검")) { s.startHumanCheck() }.chip()
            Button(tr("잠금")) { s.perform(.lock) }.chip()
            Button(tr("감추기")) { s.hideFromButton() }.chip()
            Button(tr("종료")) { s.quit() }.chip()
        }
    }

    private func toggle(_ o: Overlay) { s.overlay = s.overlay == o ? .none : o }
}

// MARK: 점검 카드

/// 사람이 하는 점검. 카드 전체가 분홍이고, OBS 미리보기에 이 분홍이 안 보이면 통과다.
private struct HumanCheckCard: View {
    @EnvironmentObject var s: AppState
    let endsAt: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 끝나는 때에 맞춘 1초 간격. 시작점을 지난 때로 잡아야 지금부터 바로 똑딱인다.
            TimelineView(.periodic(from: endsAt.addingTimeInterval(-120), by: 1)) { context in
                Text(tr("점검 중 (%1초)", max(0, Int(endsAt.timeIntervalSince(context.date).rounded()))))
                    .font(.system(size: 22, weight: .bold)).monospacedDigit().foregroundStyle(Color.black)
            }
            WrapText(tr("OBS 미리보기를 보세요. 아래 초록 띠는 보이고 이 분홍 카드는 안 보여야 합니다."), size: 15, weight: .medium, color: .black)
            FlowLayout(spacing: 6, lineSpacing: 6) {
                Button(tr("초록만 보임 (통과)")) { s.finishHumanCheck(passed: true) }.buttonStyle(CheckButtonStyle()).focusable(false)
                Button(tr("분홍도 보임")) { s.finishHumanCheck(passed: false) }.buttonStyle(CheckButtonStyle()).focusable(false)
                Button(tr("초록도 안 보임")) { s.finishHumanCheckInconclusive() }.buttonStyle(CheckButtonStyle()).focusable(false)
                Button(tr("취소")) { s.finishHumanCheck(passed: nil) }.buttonStyle(CheckButtonStyle()).focusable(false)
            }
        }
        .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.checkPink, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }
}

/// 분홍 카드 위의 단추. 검은 바탕에 흰 글자.
private struct CheckButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.white).lineLimit(1)
            .padding(.horizontal, 12).frame(height: 30)
            .background(Color.black, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

// MARK: 글자 모양 맞추기

/// 시간과 숫자를 글로 바꾼다.
enum Format {
    /// 74초 → "01:14"
    static func clock(_ t: TimeInterval) -> String {
        let total = max(0, Int(t))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    /// 남은 시간 어림. 5초 단위로 맞춘다. 80초 → "약 1분 20초"
    static func about(_ t: TimeInterval) -> String {
        let total = max(5, Int((t / 5).rounded()) * 5)
        let m = total / 60, sec = total % 60
        if m == 0 { return tr("약 %1초", sec) }
        return sec == 0 ? tr("약 %1분", m) : tr("약 %1분 %2초", m, sec)
    }

    /// 쉼의 길이. 2.0 → "2초", 1.5 → "1.5초"
    static func seconds(_ v: Double) -> String {
        tr("%1초", v == v.rounded() ? "\(Int(v))" : String(format: "%.1f", v))
    }
}

// MARK: 배치 도구

/// 주어진 높이와 상관없이 내용의 제 높이를 알려 주고, 내용을 위쪽에 붙여 놓는다.
/// 창 높이를 재는 쪽이 어떤 높이를 내밀어도 같은 답이 나온다. 높이는 점 단위로 올림한다.
struct NaturalHeight: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // 가장 작은 크기와 가장 큰 크기를 묻는 물음에는 '제한 없음'으로 답한다(창 크기를 묶지 않게).
        if proposal.width == 0 { return .zero }
        if let w = proposal.width, !w.isFinite { return CGSize(width: CGFloat.infinity, height: CGFloat.infinity) }
        let w = max(proposal.width ?? 440, 200)
        let h = subviews.map { $0.sizeThatFits(ProposedViewSize(width: w, height: nil)).height }.max() ?? 0
        return CGSize(width: w, height: h.rounded(.up))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for v in subviews {
            let natural = v.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
            v.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: max(natural, bounds.height)))
        }
    }
}

/// CardStack 에서 남은 높이를 받는 칸인지.
private struct StretchKey: LayoutValueKey { static let defaultValue = false }
/// CardStack 에서 이 칸 위의 틈. nil 이면 기본 틈.
private struct GapKey: LayoutValueKey { static let defaultValue: CGFloat? = nil }

extension View {
    /// CardStack 안에서: 남은 높이만큼만 차지하는 칸.
    func stretch() -> some View { layoutValue(key: StretchKey.self, value: true) }
    /// CardStack 안에서: 이 칸 위의 틈.
    func gap(_ points: CGFloat) -> some View { layoutValue(key: GapKey.self, value: points) }
}

/// 세로로 쌓는다. stretch() 표시가 있는 칸에는 남은 높이만 내주어 전체가 maxHeight 를 넘지 않게 한다.
/// 내민 높이는 쓰지 않는다.
struct CardStack: Layout {
    var spacing: CGFloat = 10
    var maxHeight: CGFloat
    /// 늘어나는 칸이 적어도 가지는 높이.
    var minStretch: CGFloat = 60

    private func measure(width: CGFloat, subviews: Subviews) -> [CGSize] {
        var sizes = [CGSize](repeating: .zero, count: subviews.count)
        var used: CGFloat = 0
        var flexible: [Int] = []
        for (i, v) in subviews.enumerated() {
            if i > 0 { used += v[GapKey.self] ?? spacing }
            if v[StretchKey.self] { flexible.append(i); continue }
            sizes[i] = v.sizeThatFits(ProposedViewSize(width: width, height: nil))
            used += sizes[i].height
        }
        for i in flexible {
            let room = max(minStretch, maxHeight - used)
            var size = subviews[i].sizeThatFits(ProposedViewSize(width: width, height: room))
            size.height = min(size.height, room)
            sizes[i] = size
            used += size.height
        }
        return sizes
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 440
        let sizes = measure(width: width, subviews: subviews)
        var height: CGFloat = 0
        for (i, v) in subviews.enumerated() {
            if i > 0 { height += v[GapKey.self] ?? spacing }
            height += sizes[i].height
        }
        return CGSize(width: width, height: height.rounded(.up))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = measure(width: bounds.width, subviews: subviews)
        var y = bounds.minY
        for (i, v) in subviews.enumerated() {
            if i > 0 { y += v[GapKey.self] ?? spacing }
            v.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: sizes[i].height))
            y += sizes[i].height
        }
    }
}

/// 내용에 주어진 높이를 그대로 내민다. 내용이 그래도 더 크면 주어진 높이만 차지하고 위쪽부터 보인다.
/// 넘친 부분을 자르는 일은 .clipped() 가 한다.
struct TopClip: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let v = subviews.first else { return .zero }
        let fitted = v.sizeThatFits(proposal)
        return CGSize(width: fitted.width, height: min(fitted.height, proposal.height ?? fitted.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

/// 내용이 max 보다 크면 max 만큼만 차지한다. 안에 ScrollView 를 둔 목록에 쓴다.
struct CapHeight: Layout {
    var max: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let v = subviews.first else { return .zero }
        let natural = v.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? natural.width, height: min(natural.height, max))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

/// 왼쪽부터 놓다가 자리가 모자라면 다음 줄로 넘긴다. 단추 줄에 쓴다.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4
    var lineSpacing: CGFloat = 4
    /// true 면 줄 수는 그대로 두고 줄마다 비슷한 길이가 되게 나눈다(마지막 줄에 한두 개만 남지 않게).
    var balanced = false

    private func rows(width: CGFloat, sizes: [CGSize]) -> (frames: [CGRect], size: CGSize, count: Int) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0, count = sizes.isEmpty ? 0 : 1
        for size in sizes {
            if x > 0, x + size.width > width + 0.5 {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
                count += 1
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = Swift.max(rowHeight, size.height)
            widest = Swift.max(widest, x - spacing)
        }
        return (frames, CGSize(width: widest, height: y + rowHeight), count)
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (frames: [CGRect], size: CGSize) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let greedy = rows(width: width, sizes: sizes)
        guard balanced, greedy.count > 1, width.isFinite else { return (greedy.frames, greedy.size) }
        // 같은 줄 수가 나오는 가장 좁은 너비를 찾는다.
        var low = sizes.map(\.width).max() ?? 0, high = width, best = greedy
        for _ in 0..<12 where high - low > 1 {
            let mid = (low + high) / 2
            let trial = rows(width: mid, sizes: sizes)
            if trial.count == greedy.count { best = trial; high = mid } else { low = mid }
        }
        return (best.frames, best.size)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = arrange(width: bounds.width, subviews: subviews).frames
        for (v, f) in zip(subviews, frames) {
            v.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), anchor: .topLeading, proposal: ProposedViewSize(f.size))
        }
    }
}
