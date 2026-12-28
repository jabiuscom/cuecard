import SwiftUI
import AppKit
import CueCore

// 덮개 화면: 대본 고르기, 섹션 건너뛰기, 설정.
// 모두 카드 안에 그린다. 따로 창을 띄우면 그 창이 녹화에 찍힐 수 있기 때문이다.
// 같은 까닭으로 글자 입력 칸, 메뉴, 풍선 도움말은 쓰지 않는다.

/// 지금 열린 덮개 화면을 그린다. 카드보다 길면 안에서 굴려 본다.
struct OverlayHost: View {
    @EnvironmentObject var s: AppState

    var body: some View {
        ViewThatFits(in: .vertical) {
            panel
            ScrollView(.vertical) { panel }.focusable(false)
        }
    }

    @ViewBuilder private var panel: some View {
        switch s.overlay {
        case .scripts: ScriptsOverlay()
        case .sections: SectionsOverlay()
        case .settings: SettingsOverlay()
        case .none: EmptyView()
        }
    }
}

/// 덮개 화면의 틀: 제목과 '닫기' 단추, 그 아래 내용.
private struct OverlayFrame<Content: View>: View {
    @EnvironmentObject var s: AppState
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                Button(tr("닫기")) { s.overlay = .none }.chip()
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 긴 목록. 높이가 정해진 값을 넘으면 그 안에서 굴려 본다.
private struct CappedList<Content: View>: View {
    var maxHeight: CGFloat = 264
    @ViewBuilder var content: Content

    var body: some View {
        CapHeight(max: maxHeight) {
            ViewThatFits(in: .vertical) {
                rows
                ScrollView(.vertical) { rows }.focusable(false)
            }
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 4) { content }
    }
}

// MARK: 대본

/// 대본 목록의 한 줄에 쓰는 값.
struct LibraryItem: Identifiable {
    let url: URL
    /// 마지막으로 고친 때.
    let modified: Date?
    var id: URL { url }
}

/// 대본 고르기. 대본 폴더의 파일을 최근에 고친 것부터 보여 준다.
struct ScriptsOverlay: View {
    @EnvironmentObject var s: AppState
    /// 그림으로 찍어 볼 때만 넣는 가짜 목록. 보통은 nil 이고 s.libraryFiles() 를 쓴다.
    @MainActor static var previewItems: [LibraryItem]?

    /// 방금 읽은 목록. 화면이 자주 다시 그려져도 폴더를 1초에 한 번만 읽는다.
    @MainActor private static var listed: (at: Date, items: [LibraryItem])?

    private var items: [LibraryItem] {
        if let preview = Self.previewItems { return preview }
        if let recent = Self.listed, Date().timeIntervalSince(recent.at) < 1 { return recent.items }
        let fresh = s.libraryFiles().map { LibraryItem(url: $0, modified: Self.modified($0)) }
        Self.listed = (Date(), fresh)
        return fresh
    }

    var body: some View {
        let items = self.items
        OverlayFrame(title: tr("대본")) {
            current
            if items.isEmpty {
                WrapText(tr("대본 폴더에 파일이 없습니다. '폴더 열기'로 폴더를 열어 .txt 파일을 넣거나, 파일을 이 카드 위로 끌어다 놓으세요."), size: 12.5, color: Theme.text2)
                    .padding(.vertical, 4)
            } else {
                CappedList {
                    ForEach(items) { item in
                        let isCurrent = item.url.standardizedFileURL == s.scriptURL?.standardizedFileURL
                        Button { s.open(item.url) } label: { ScriptRow(item: item, current: isCurrent) }
                            .buttonStyle(RowButtonStyle(current: isCurrent)).focusable(false)
                    }
                }
            }
            FlowLayout(spacing: 4, lineSpacing: 4) {
                Button(tr("다른 파일…")) { s.pickFile() }.chip()
                Button(tr("편집")) { s.editScript() }.chip().disabled(s.scriptURL == nil)
                Button(tr("폴더 열기")) { s.revealLibrary() }.chip()
            }
        }
    }

    /// 지금 열려 있는 대본. 파일이 사라졌으면 그것도 알린다.
    @ViewBuilder private var current: some View {
        if let name = s.scriptURL?.lastPathComponent ?? (s.hasScript ? s.script.title : nil) {
            VStack(alignment: .leading, spacing: 2) {
                WrapText(tr("지금 대본: %1", name), size: 12.5, color: Theme.text2)
                if s.fileMissing {
                    WrapText(tr("이 파일이 없어졌습니다. 읽어 둔 대본은 그대로 씁니다."), size: 12.5, color: Theme.bad)
                }
                ForEach(Array(s.script.warnings.prefix(4).enumerated()), id: \.offset) { _, warning in
                    WrapText(tr("알림: %1", warning), size: 12.5, color: Theme.warn)
                }
                if s.script.warnings.count > 4 {
                    WrapText(tr("그 밖에 %1개", s.script.warnings.count - 4), size: 12.5, color: Theme.warn)
                }
            }
        } else {
            WrapText(tr("열어 둔 대본이 없습니다."), size: 12.5, color: Theme.text2)
        }
    }

    private static func modified(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }
}

/// 대본 목록의 한 줄: 파일 이름과 고친 날짜.
private struct ScriptRow: View {
    let item: LibraryItem
    let current: Bool

    /// 언어마다 하나씩. "12월 28일 15:04", "Dec 28, 15:04"
    private static let dateFormats: [Lang: DateFormatter] = Dictionary(uniqueKeysWithValues: Lang.allCases.map { lang in
        let f = DateFormatter()
        f.locale = lang.locale
        f.setLocalizedDateFormatFromTemplate("MMMdHHmm")
        return (lang, f)
    })

    var body: some View {
        HStack(spacing: 8) {
            Text(item.url.lastPathComponent)
                .font(.system(size: 12.5, weight: current ? .semibold : .regular))
                .foregroundStyle(current ? Theme.accent : Theme.text)
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            if let date = item.modified {
                Text(Self.dateFormats[L10n.lang]?.string(from: date) ?? "")
                    .font(.system(size: 11)).monospacedDigit().foregroundStyle(Theme.text3).lineLimit(1).fixedSize()
            }
        }
    }
}

// MARK: 섹션

/// 섹션 건너뛰기. 섹션이 없는 대본이면 큐를 번호로 보여 준다.
struct SectionsOverlay: View {
    @EnvironmentObject var s: AppState

    var body: some View {
        OverlayFrame(title: s.script.sections.isEmpty ? tr("큐") : tr("섹션")) {
            if !s.hasScript {
                WrapText(tr("열어 둔 대본이 없습니다."), size: 12.5, color: Theme.text2).padding(.vertical, 4)
            } else if s.script.sections.isEmpty {
                CappedList {
                    ForEach(s.script.cues) { cue in
                        row(title: Self.firstWords(of: cue), detail: "\(cue.id + 1)", current: cue.id == s.index, target: cue.id)
                    }
                }
            } else {
                CappedList {
                    ForEach(Array(s.script.sections.enumerated()), id: \.offset) { i, section in
                        let count = s.script.cues.reduce(0) { $1.section == i ? $0 + 1 : $0 }
                        row(title: section.title, detail: tr("큐 %1개", count), current: s.currentCue?.section == i, target: section.firstCue)
                    }
                }
            }
        }
    }

    private func row(title: String, detail: String, current: Bool, target: Int) -> some View {
        Button {
            s.jump(to: target)
            s.overlay = .none
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 12.5, weight: current ? .semibold : .regular))
                    .foregroundStyle(current ? Theme.accent : Theme.text)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 8)
                Text(detail).font(.system(size: 11)).monospacedDigit().foregroundStyle(Theme.text3).lineLimit(1).fixedSize()
            }
        }
        .buttonStyle(RowButtonStyle(current: current)).focusable(false)
    }

    /// 큐의 첫머리. 읽을 말이 없으면 첫 지시를 보인다.
    private static func firstWords(of cue: Cue) -> String {
        let spoken = cue.spokenText
        if !spoken.isEmpty { return spoken }
        for line in cue.lines {
            switch line {
            case .direction(let tag, let text, let pause):
                if let pause { return "[" + tr("쉼 %1", Format.seconds(pause)) + "]" }
                return tag.isEmpty ? "[" + text + "]" : "[" + tag + "] " + text
            case .note(let text): return "(" + text + ")"
            case .spoken: continue
            }
        }
        return ""
    }
}

// MARK: 설정

/// 설정. 바꾸면 바로 카드에 보이고 저장된다.
struct SettingsOverlay: View {
    @EnvironmentObject var s: AppState

    var body: some View {
        OverlayFrame(title: tr("설정")) {
            SettingSlider(label: tr("글자 크기"), value: "\(Int(s.fontSize))", position: fontSize, range: 24...48)
            SettingSlider(label: tr("바탕 불투명도"), value: "\(Int((s.opacity * 100).rounded()))%", position: opacity, range: 60...100)
            SettingSlider(label: tr("자동 넘김 속도 (분당 글자 수)"), value: "\(s.charsPerMinute)", position: speed, range: 180...400)
            if let fromScript = s.script.charsPerMinute {
                WrapText(tr("이 대본에는 @속도 %1 이 적혀 있어 그 값으로 넘깁니다.", fromScript), size: 11.5, color: Theme.warn)
            }
            HStack(spacing: 8) {
                Text(tr("다음 큐 미리보기")).font(.system(size: 12)).foregroundStyle(Theme.text2)
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { n in
                        Button(n == 0 ? tr("없음") : tr("%1개", n)) { s.previewCount = n }.chip(primary: s.previewCount == n)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("언어")).font(.system(size: 12)).foregroundStyle(Theme.text2)
                HStack(spacing: 4) {
                    Button(tr("시스템")) { s.language = nil }.chip(primary: s.language == nil)
                    ForEach(Lang.allCases, id: \.self) { lang in
                        Button(lang.name) { s.language = lang }.chip(primary: s.language == lang)
                    }
                }
            }
            Button(tr("카메라 아래로 (위치 되돌리기)")) { s.resetPosition() }.chip()
            hotkeys
            Text(tr("큐카드 %1", AppInfo.version == "dev" ? tr("개발판") : AppInfo.version)).font(.system(size: 11)).foregroundStyle(Theme.text3)
        }
    }

    /// 단축키 표. 키보드용과 버튼 장치용 두 가지를 다 보인다.
    private var hotkeys: some View {
        VStack(alignment: .leading, spacing: 6) {
            Rectangle().fill(Theme.line).frame(height: 1)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                GridRow {
                    Text(tr("단축키"))
                    Text(tr("키보드"))
                    Text(tr("버튼 장치"))
                }
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.text3)
                ForEach(Hotkeys.rows, id: \.command) { row in
                    GridRow {
                        Text(row.title).foregroundStyle(Theme.text2)
                        Text(row.keys).foregroundStyle(failed(row, row.keys) ? Theme.bad : Theme.text)
                        Text(row.deckKeys).foregroundStyle(failed(row, row.deckKeys) ? Theme.bad : Theme.text)
                    }
                    .font(.system(size: 12))
                }
            }
            WrapText(tr("다른 앱을 쓰는 중에도 먹습니다. 버튼 장치에는 오른쪽 칸의 키를 넣으세요."), size: 11.5, color: Theme.text3)
        }
    }

    /// 등록에 실패한 단축키인지.
    private func failed(_ row: HotkeyRow, _ keys: String) -> Bool {
        s.hotkeyFailures.contains { $0.name == row.name && $0.keys == keys }
    }

    private var fontSize: Binding<Double> {
        Binding(get: { s.fontSize }, set: { v in
            let stepped = min(48, max(24, (v / 2).rounded() * 2))
            if stepped != s.fontSize { s.fontSize = stepped }
        })
    }

    private var opacity: Binding<Double> {
        Binding(get: { s.opacity * 100 }, set: { v in
            let stepped = min(100, max(60, v.rounded())) / 100
            if stepped != s.opacity { s.opacity = stepped }
        })
    }

    private var speed: Binding<Double> {
        Binding(get: { Double(s.charsPerMinute) }, set: { v in
            let stepped = min(400, max(180, Int((v / 10).rounded()) * 10))
            if stepped != s.charsPerMinute { s.charsPerMinute = stepped }
        })
    }

}

/// 설정의 한 칸: 이름과 지금 값, 그 아래 밀어서 바꾸는 막대.
private struct SettingSlider: View {
    let label: String
    let value: String
    let position: Binding<Double>
    let range: ClosedRange<Double>

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(label).font(.system(size: 12)).foregroundStyle(Theme.text2).lineLimit(1)
                Spacer(minLength: 8)
                Text(value).font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(Theme.text).fixedSize()
            }
            Slider(value: position, in: range)
                .controlSize(.small)
                .tint(Theme.accent)
                .focusable(false)
                .accessibilityLabel(label)
        }
    }
}
