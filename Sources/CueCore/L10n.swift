import Foundation

/// 화면에 쓰는 언어.
public enum Lang: String, CaseIterable, Sendable {
    case ko, en, ja, zh

    /// 그 언어로 쓴 이름. 고르는 단추에 쓴다.
    public var name: String {
        switch self {
        case .ko: return "한국어"
        case .en: return "English"
        case .ja: return "日本語"
        case .zh: return "简体中文"
        }
    }

    /// 날짜를 적을 때 쓰는 지역.
    public var locale: Locale {
        Locale(identifier: self == .zh ? "zh_Hans" : rawValue)
    }

    /// 선호 언어 목록(["ja-JP", "en-US"])에서 처음으로 맞는 것. 하나도 없으면 영어.
    public static func best(for preferred: [String]) -> Lang {
        for tag in preferred {
            if let lang = Lang(rawValue: String(tag.lowercased().prefix { $0 != "-" && $0 != "_" })) { return lang }
        }
        return .en
    }

    /// macOS 설정의 언어.
    public static var system: Lang { best(for: Locale.preferredLanguages) }
}

/// 번역 표를 찾는다. 열쇠는 한국어 문장 그 자체라, 코드에 문장이 그대로 보인다.
/// 새 문장을 쓰면 표에도 넣는다. 빠뜨리면 L10nTests 가 잡는다.
public enum L10n {
    /// 지금 언어. 메인 스레드에서만 바꾼다.
    nonisolated(unsafe) public static var lang: Lang = .ko

    /// 지금 언어의 틀. 표에 없으면 한국어 그대로.
    static func template(_ key: String, _ lang: Lang) -> String {
        guard lang != .ko, let row = table[key] else { return key }
        switch lang {
        case .ko: return key
        case .en: return row.en
        case .ja: return row.ja
        case .zh: return row.zh
        }
    }

    /// %1, %2 자리에 값을 넣는다. 한 번만 훑으므로 값 안에 "%2" 가 들어 있어도 건드리지 않는다.
    static func fill(_ template: String, _ values: [String]) -> String {
        guard !values.isEmpty, template.contains("%") else { return template }
        let chars = Array(template)
        var out = ""
        var i = 0
        while i < chars.count {
            if chars[i] == "%", i + 1 < chars.count, let n = chars[i + 1].wholeNumberValue, n >= 1, n <= values.count {
                out += values[n - 1]
                i += 2
            } else {
                out.append(chars[i])
                i += 1
            }
        }
        return out
    }

    struct Row { let en, ja, zh: String }
    private static func t(_ en: String, _ ja: String, _ zh: String) -> Row { Row(en: en, ja: ja, zh: zh) }

    static let table: [String: Row] = [
        // 단추 줄
        "대본": t("Scripts", "台本", "脚本"),
        "섹션": t("Sections", "セクション", "章节"),
        "◀ 이전": t("◀ Prev", "◀ 前へ", "◀ 上一段"),
        "다음 ▶": t("Next ▶", "次へ ▶", "下一段 ▶"),
        "처음": t("Start", "最初", "开头"),
        "자동": t("Auto", "自動", "自动"),
        "음성": t("Voice", "音声", "语音"),
        "가−": t("A−", "あ−", "字−"),
        "가+": t("A+", "あ+", "字+"),
        "글자 작게": t("Smaller text", "文字を小さく", "缩小文字"),
        "글자 크게": t("Larger text", "文字を大きく", "放大文字"),
        "설정": t("Settings", "設定", "设置"),
        "점검": t("Check", "チェック", "检查"),
        "잠금": t("Lock", "ロック", "锁定"),
        "감추기": t("Hide", "隠す", "隐藏"),
        "종료": t("Quit", "終了", "退出"),
        "닫기": t("Close", "閉じる", "关闭"),
        "취소": t("Cancel", "キャンセル", "取消"),

        // 카드
        "긴 큐": t("Long cue", "長いキュー", "过长"),
        "지시": t("Action", "指示", "指示"),
        "지시 %1 %2": t("Action %1 %2", "指示 %1 %2", "指示 %1 %2"),
        "쉼 %1": t("Pause %1", "間 %1", "停顿 %1"),
        "다음": t("Next", "次", "下一段"),
        "끝": t("End", "終わり", "结束"),
        "끝 · %1": t("End · %1", "終わり · %1", "结束 · %1"),
        "대본을 여기로 끌어다 놓거나 아래 '대본'을 누르세요": t("Drop a script here, or press Scripts below", "台本をここにドロップするか、下の「台本」を押してください", "将脚本拖到这里，或按下方的“脚本”"),
        "녹화에 보일 수 있어 대본을 가렸습니다": t("The script is blanked because it could show in the recording", "録画に映る可能性があるため、台本を隠しました", "脚本可能会被录进画面，已将其遮住"),
        "단축키 등록 실패: %1": t("Hotkeys not registered: %1", "登録できなかったショートカット: %1", "快捷键注册失败：%1"),
        "잠금 %1": t("Locked %1", "ロック中 %1", "已锁定 %1"),
        "자동 · 눌러야 넘어감": t("Auto · press Next to go on", "自動 · 押すと進みます", "自动 · 需按键继续"),

        "음성 · 준비 중": t("Voice · starting", "音声 · 準備中", "语音 · 准备中"),
        "음성 · 듣는 중": t("Voice · listening", "音声 · 聞き取り中", "语音 · 聆听中"),
        "음성 · 다음 말을 하면 넘어감": t("Voice · say the next cue to go on", "音声 · 次の言葉で進みます", "语音 · 说下一段即可继续"),

        // 시간
        "약 %1초": t("~%1s", "約%1秒", "约%1秒"),
        "약 %1분": t("~%1m", "約%1分", "约%1分钟"),
        "약 %1분 %2초": t("~%1m %2s", "約%1分%2秒", "约%1分%2秒"),
        "%1초": t("%1s", "%1秒", "%1秒"),

        // 녹화 숨김 표시
        "녹화 숨김": t("Hidden from recording", "録画に非表示", "录制中隐藏"),
        "점검 필요": t("Check needed", "チェックが必要", "需要检查"),
        "점검 실패 · 녹화에 보임": t("Check failed · visible in recording", "チェック失敗 · 録画に映ります", "检查未通过 · 会被录到"),
        "확인 못 함": t("Not confirmed", "確認できません", "无法确认"),
        "확인 전": t("Not checked yet", "未確認", "尚未确认"),
        "녹화에 보일 수 있음": t("May show in recording", "録画に映る可能性あり", "可能被录到"),
        "녹화에 보일 수 있는 창이 있습니다": t("A window may show in the recording", "録画に映る可能性のあるウインドウがあります", "有窗口可能会被录到"),
        "숨김 상태를 읽지 못했습니다": t("Could not read the hidden state", "非表示の状態を読み取れませんでした", "无法读取隐藏状态"),

        // 점검
        "점검 중 (%1초)": t("Checking (%1s)", "チェック中（%1秒）", "检查中（%1秒）"),
        "OBS 미리보기를 보세요. 아래 초록 띠는 보이고 이 분홍 카드는 안 보여야 합니다.": t("Look at the OBS preview. You should see the green strip below, but not this pink card.", "OBS のプレビューを見てください。下の緑の帯が見え、このピンクのカードは見えないのが正常です。", "请看 OBS 预览。应能看到下方的绿条，而看不到这张粉色卡片。"),
        "초록만 보임 (통과)": t("Only green (pass)", "緑だけ見える（合格）", "只见绿条（通过）"),
        "분홍도 보임": t("Pink too", "ピンクも見える", "也见粉色"),
        "초록도 안 보임": t("No green either", "緑も見えない", "绿条也看不到"),
        "점검 통과": t("Check passed", "チェック合格", "检查通过"),
        "점검 시간이 지났습니다. 점검을 다시 눌러 주세요.": t("The check timed out. Press Check again.", "チェックの時間が切れました。もう一度「チェック」を押してください。", "检查已超时。请再按一次“检查”。"),
        "녹화에 보입니다. 창을 녹화하지 않는 모니터로 옮기세요.": t("The card shows in the recording. Move it to a display you are not recording.", "録画に映っています。録画しないディスプレイにカードを移動してください。", "卡片会被录到。请把它移到不录制的显示器上。"),
        "점검하지 못했습니다. OBS 미리보기에 이 모니터가 보이게 한 뒤 다시 눌러 주세요.": t("Nothing was checked. Make the OBS preview show this display, then press Check again.", "チェックできませんでした。OBS のプレビューにこのディスプレイを表示してから、もう一度押してください。", "未能完成检查。请让 OBS 预览显示这台显示器，然后再按一次。"),

        // 단축키
        "이전": t("Previous", "前へ", "上一段"),
        "다음 섹션": t("Next section", "次のセクション", "下一章节"),
        "이전 섹션": t("Previous section", "前のセクション", "上一章节"),
        "자동 넘김": t("Auto-advance", "自動送り", "自动翻段"),
        "음성 넘김": t("Voice-advance", "音声送り", "语音翻段"),
        "카드 감추기/보이기": t("Hide/show the card", "カードを隠す/表示", "隐藏/显示卡片"),
        "처음으로": t("Back to the start", "最初に戻る", "回到开头"),
        "방송 잠금": t("Lock", "ロック", "锁定"),
        "단축키": t("Hotkeys", "ショートカット", "快捷键"),
        "키보드": t("Keyboard", "キーボード", "键盘"),
        "버튼 장치": t("Button deck", "ボタンデバイス", "按键设备"),
        "다른 앱을 쓰는 중에도 먹습니다. 버튼 장치에는 오른쪽 칸의 키를 넣으세요.": t("These work while you use other apps. For a button deck, use the keys on the right.", "ほかのアプリの使用中も効きます。ボタンデバイスには右の列のキーを設定してください。", "使用其他 App 时也有效。按键设备请设置右列的按键。"),

        // 대본 화면
        "대본 폴더에 파일이 없습니다. '폴더 열기'로 폴더를 열어 .txt 파일을 넣거나, 파일을 이 카드 위로 끌어다 놓으세요.": t("The script folder is empty. Press Open folder and add a .txt file, or drop a file on this card.", "台本フォルダにファイルがありません。「フォルダを開く」から .txt ファイルを入れるか、このカードにファイルをドロップしてください。", "脚本文件夹是空的。请按“打开文件夹”放入 .txt 文件，或把文件拖到这张卡片上。"),
        "다른 파일…": t("Other file…", "ほかのファイル…", "其他文件…"),
        "편집": t("Edit", "編集", "编辑"),
        "폴더 열기": t("Open folder", "フォルダを開く", "打开文件夹"),
        "지금 대본: %1": t("Current script: %1", "現在の台本: %1", "当前脚本：%1"),
        "이 파일이 없어졌습니다. 읽어 둔 대본은 그대로 씁니다.": t("This file is gone. The script already loaded stays in use.", "このファイルは見つかりません。読み込み済みの台本をそのまま使います。", "此文件已不存在。将继续使用已读入的脚本。"),
        "알림: %1": t("Notice: %1", "お知らせ: %1", "提醒：%1"),
        "그 밖에 %1개": t("%1 more", "ほか %1 件", "另有 %1 条"),
        "열어 둔 대본이 없습니다.": t("No script is open.", "台本が開かれていません。", "没有打开的脚本。"),
        "큐": t("Cues", "キュー", "段落"),
        "큐 %1개": t("Cues: %1", "キュー %1 個", "%1 段"),
        "대본 파일(.txt, .md)을 고르세요": t("Choose a script file (.txt, .md)", "台本ファイル（.txt、.md）を選んでください", "请选择脚本文件（.txt、.md）"),
        "열기": t("Open", "開く", "打开"),

        // 설정 화면
        "글자 크기": t("Text size", "文字サイズ", "文字大小"),
        "바탕 불투명도": t("Background opacity", "背景の不透明度", "背景不透明度"),
        "자동 넘김 속도 (분당 글자 수)": t("Auto-advance speed (280 ≈ 150 words a minute)", "自動送りの速さ（1分あたりの文字数）", "自动翻段速度（每分钟字数）"),
        "이 대본에는 @속도 %1 이 적혀 있어 그 값으로 넘깁니다.": t("This script sets @speed %1, so that value is used.", "この台本には @速度 %1 の指定があるため、その値を使います。", "此脚本写有 @速度 %1，将按该值翻段。"),
        "다음 큐 미리보기": t("Upcoming cues shown", "次のキューの表示数", "预览后续段落"),
        "없음": t("None", "なし", "无"),
        "%1개": t("%1", "%1", "%1"),
        "카메라 아래로 (위치 되돌리기)": t("Move below the camera (reset position)", "カメラの下へ（位置を戻す）", "移到摄像头下方（重置位置）"),
        "언어": t("Language", "言語", "语言"),
        "시스템": t("System", "システム", "跟随系统"),
        "큐카드 %1": t("CueCard %1", "CueCard %1", "CueCard %1"),
        "개발판": t("dev", "開発版", "开发版"),

        // 짧은 알림
        "열어 둔 대본이 없습니다": t("No script is open", "台本が開かれていません", "没有打开的脚本"),
        "편집기를 열지 못했습니다": t("Could not open the editor", "エディタを開けませんでした", "无法打开编辑器"),
        "대본 폴더를 열지 못했습니다": t("Could not open the script folder", "台本フォルダを開けませんでした", "无法打开脚本文件夹"),
        "대본이 없습니다. '대본'을 눌러 여세요.": t("There is no script. Press Scripts to open one.", "台本がありません。「台本」を押して開いてください。", "没有脚本。请按“脚本”打开。"),
        "카드를 감춥니다. %1 를 누르거나 앱을 한 번 더 열면 다시 보입니다.": t("Hiding the card. Press %1 or open the app again to bring it back.", "カードを隠します。%1 を押すか、アプリをもう一度開くと戻ります。", "即将隐藏卡片。按 %1 或再次打开 App 即可恢复。"),
        "카드를 감춥니다. 단축키가 등록되지 않아, 앱을 한 번 더 열어야 다시 보입니다.": t("Hiding the card. Its hotkey is not registered, so open the app again to bring it back.", "カードを隠します。ショートカットが登録されていないため、戻すにはアプリをもう一度開いてください。", "即将隐藏卡片。快捷键未注册，需再次打开 App 才能恢复。"),
        "잠금 단축키(%1)를 등록하지 못해 잠그지 않았습니다. 잠그면 풀 길이 없습니다.": t("Not locked: the lock hotkey (%1) is not registered, so there would be no key to unlock it.", "ロックのショートカット（%1）を登録できなかったため、ロックしませんでした。解除できなくなるためです。", "锁定快捷键（%1）未能注册，因此没有锁定，否则将无法解锁。"),
        "잠갔습니다. 풀 때는 %1 를 누르세요.": t("Locked. Press %1 to unlock.", "ロックしました。解除するには %1 を押してください。", "已锁定。按 %1 解锁。"),
        "파일을 읽지 못했습니다: %1": t("Could not read the file: %1", "ファイルを読めませんでした: %1", "无法读取文件：%1"),
        "파일이 너무 큽니다: %1": t("The file is too large: %1", "ファイルが大きすぎます: %1", "文件太大：%1"),
        "파일의 글자를 읽지 못했습니다. UTF-8로 저장해 주세요: %1": t("Could not read the text. Save the file as UTF-8: %1", "文字を読み取れませんでした。UTF-8 で保存してください: %1", "无法识别文字。请以 UTF-8 保存：%1"),
        "대본 파일이 없어졌습니다. 읽어 둔 대본으로 계속합니다.": t("The script file is gone. Continuing with the script already loaded.", "台本ファイルが見つかりません。読み込み済みの台本で続けます。", "脚本文件已不存在。将继续使用已读入的脚本。"),
        "바뀐 파일의 글자를 읽지 못해 보던 대본을 그대로 씁니다": t("Could not read the changed file, so the current script stays", "変更後のファイルを読めないため、今の台本をそのまま使います", "无法读取更改后的文件，继续使用当前脚本"),
        "대본을 다시 읽었습니다": t("Script reloaded", "台本を読み直しました", "已重新读取脚本"),
        "%1 (알림 %2개, '대본'에서 볼 수 있습니다)": t("%1 (%2 notices, see Scripts)", "%1（お知らせ %2 件、「台本」で確認できます）", "%1（共 %2 条提醒，可在“脚本”中查看）"),
        "마이크 '%1' 로 듣습니다. 소리는 이 맥 밖으로 나가지 않습니다.": t("Listening with ‘%1’. The sound never leaves this Mac.", "マイク「%1」で聞き取ります。音声がこの Mac の外に出ることはありません。", "正在用麦克风“%1”聆听。声音不会离开这台 Mac。"),
        "음성 인식 파일을 받는 중입니다. 이 언어를 처음 쓸 때 한 번만 받습니다.": t("Downloading the speech file. This happens once per language.", "音声認識ファイルをダウンロード中です。この言語を初めて使うときだけ行います。", "正在下载语音识别文件。每种语言只需下载一次。"),
        "마이크가 없습니다.": t("There is no microphone.", "マイクがありません。", "没有麦克风。"),
        "마이크를 쓸 수 없습니다. 시스템 설정 > 개인정보 보호 및 보안 > 마이크에서 큐카드를 켜 주세요.": t("The microphone is blocked. Turn on CueCard in System Settings > Privacy & Security > Microphone.", "マイクを使えません。システム設定 > プライバシーとセキュリティ > マイクで CueCard をオンにしてください。", "无法使用麦克风。请在 系统设置 > 隐私与安全性 > 麦克风 中打开 CueCard。"),
        "이 대본의 언어로는 음성 넘김을 쓸 수 없습니다.": t("Voice-advance does not support the language of this script.", "この台本の言語では音声送りを使えません。", "语音翻段不支持此脚本的语言。"),
        "음성 인식을 시작하지 못했습니다: %1": t("Could not start listening: %1", "音声認識を開始できませんでした: %1", "无法开始语音识别：%1"),
        "txt, md 파일만 열 수 있습니다": t("Only .txt and .md files can be opened", "開けるのは .txt と .md だけです", "只能打开 .txt 和 .md 文件"),
        "쓸 수 있는 명령: %1": t("Available commands: %1", "使えるコマンド: %1", "可用命令：%1"),

        // 대본을 읽으며 남기는 알림
        "파일의 글자를 읽지 못했습니다. UTF-8로 저장해 주세요.": t("Could not read the text. Save the file as UTF-8.", "文字を読み取れませんでした。UTF-8 で保存してください。", "无法识别文字。请以 UTF-8 保存。"),
        "읽을 큐가 없습니다.": t("There are no cues to read.", "読むキューがありません。", "没有可读的段落。"),
        "알 수 없는 설정: @%1": t("Unknown setting: @%1", "不明な設定: @%1", "未知设置：@%1"),
        "@%1 값을 읽지 못했습니다: %2": t("Could not read the value of @%1: %2", "@%1 の値を読めませんでした: %2", "无法读取 @%1 的值：%2"),
        "큐 %1번이 깁니다 (%2자). 빈 줄로 나누면 읽기 쉽습니다.": t("Cue %1 is long (%2 characters). Split it with a blank line to make it easier to read.", "キュー %1 が長めです（%2 文字）。空行で分けると読みやすくなります。", "第 %1 段较长（%2 字）。用空行分开会更易读。"),
    ]
}

/// 지금 언어로 바꾼 문장. 한국어 문장을 그대로 넘기고, 바뀌는 값은 %1, %2 자리에 넣는다.
public func tr(_ key: String, _ values: Any...) -> String {
    L10n.fill(L10n.template(key, L10n.lang), values.map { "\($0)" })
}
