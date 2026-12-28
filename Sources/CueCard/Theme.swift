import SwiftUI
import AppKit
import CueCore

/// 색. DuoCut과 같은 어두운 판에 청록 강조색.
enum Theme {
    static let bg = Color(red: 0.059, green: 0.071, blue: 0.078)       // 카드 바탕 #0F1214
    static let panel = Color(red: 0.102, green: 0.102, blue: 0.114)
    static let raised = Color(red: 0.153, green: 0.153, blue: 0.169)
    static let hover = Color(red: 0.2, green: 0.2, blue: 0.22)
    static let line = Color.white.opacity(0.07)
    static let text = Color(red: 0.949, green: 0.957, blue: 0.965)     // 읽을 말 #F2F4F6
    static let text2 = Color.white.opacity(0.56)
    static let text3 = Color.white.opacity(0.34)
    static let accent = Color(red: 0.13, green: 0.80, blue: 0.84)      // 청록
    static let good = Color(red: 0.25, green: 0.82, blue: 0.55)
    static let bad = Color(red: 0.98, green: 0.36, blue: 0.40)
    static let warn = Color(red: 0.98, green: 0.72, blue: 0.26)        // 지시
    /// 단추와 목록 줄의 바탕. 카드가 반투명해서 뒤가 밝으면 카드도 밝아지므로, 정해진 색 대신 흰빛을 얹는다.
    static let chip = Color.white.opacity(0.09)
    static let chipHover = Color.white.opacity(0.17)
    /// 쉼 지시의 회색.
    static let pause = Color(red: 0.62, green: 0.64, blue: 0.67)
    /// 점검 때 카드를 칠하는 분홍(#FF00FF). 화면에 드문 색이라 미리보기에서 바로 눈에 띈다.
    static let checkPink = Color(.sRGB, red: 1, green: 0, blue: 1, opacity: 1)

    /// 카드 모서리 둥글기.
    static let corner: CGFloat = 14

    /// 지시의 색. 장면·카메라는 청록, 쉼은 회색, 나머지는 주황.
    static func direction(tag: String, isPause: Bool) -> Color {
        if isPause { return pause }
        return ScriptParser.isSceneTag(tag) ? accent : warn
    }

    /// 0xRRGGBB 숫자를 색으로 바꾼다. 투명하지 않은 sRGB 색.
    static func rgb(_ value: UInt32) -> Color {
        Color(.sRGB, red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255, opacity: 1)
    }
}

/// 작은 글자 단추. DuoCut의 칩 모양(11.5pt, 높이 26, 둥글기 5).
struct ChipButtonStyle: ButtonStyle {
    /// 가장 자주 누르는 단추. 청록 바탕에 검은 글자.
    var primary = false
    /// 켜져 있는 상태(자동, 열려 있는 덮개 화면).
    var active = false

    func makeBody(configuration: Configuration) -> some View {
        Face(label: configuration.label, pressed: configuration.isPressed, primary: primary, active: active)
    }

    private struct Face: View {
        let label: ButtonStyleConfiguration.Label
        let pressed: Bool
        let primary: Bool
        let active: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hovering = false

        var body: some View {
            label
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(primary ? Color.black : active ? Theme.accent : Theme.text2)
                .padding(.horizontal, 6)
                .frame(minWidth: 26, minHeight: 26, maxHeight: 26)
                .background(primary ? Theme.accent : hovering && enabled ? Theme.chipHover : Theme.chip, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .opacity(!enabled ? 0.35 : pressed ? 0.75 : 1)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

/// 목록의 한 줄을 통째로 단추로 쓸 때의 모양.
struct RowButtonStyle: ButtonStyle {
    /// 지금 고른 줄.
    var current = false

    func makeBody(configuration: Configuration) -> some View {
        Face(label: configuration.label, pressed: configuration.isPressed, current: current)
    }

    private struct Face: View {
        let label: ButtonStyleConfiguration.Label
        let pressed: Bool
        let current: Bool
        @State private var hovering = false

        var body: some View {
            label
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .background(hovering ? Theme.chipHover : Color.white.opacity(current ? 0.11 : 0.055), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .opacity(pressed ? 0.75 : 1)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

extension View {
    /// 칩 단추 모양으로 만든다. 초점 테두리는 그리지 않는다.
    func chip(primary: Bool = false, active: Bool = false) -> some View {
        buttonStyle(ChipButtonStyle(primary: primary, active: active)).focusable(false)
    }
}
