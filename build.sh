#!/bin/zsh
# 큐카드 앱을 만든다:  ./build.sh   →  build/CueCard.app 과 build/cuecard-verify
#   시험을 건너뛸 때:      SKIP_TESTS=1 ./build.sh
#   금지 목록만 검사할 때:  ./build.sh lint
# 지우는 명령(rm)은 어디에도 쓰지 않는다. 정해진 자리에 덮어쓰기만 한다.
set -e
cd "$(dirname "$0")"

# MARK: 1. 금지 목록
# 이 앱은 카드 창 하나만 띄우고 소리를 내지 않는다. 알림창, 메뉴, 풍선 도움말, 글자 입력 칸처럼
# 녹화에 찍히는 창을 만들거나 소리를 내는 코드가 Sources/CueCard 에 들어오면 여기서 멈춘다.
BANNED='NSAlert
NSMenu(
NSPopover
NSStatusBar
NSSound
NSBeep
AudioServices
AVAudioPlayer
UNUserNotification
.sheet(
.popover(
.alert(
.confirmationDialog(
.contextMenu
.help(
Menu(
TextField
TextEditor
SecureField
ColorPicker
DatePicker
fileImporter
WindowGroup
Settings {
NSApp.activate
.activate(ignoringOtherApps'

# lint <폴더>: 걸린 줄을 보여 주고 1 을 돌려준다. // 뒤의 주석은 보지 않는다.
lint() {
    local dir="$1" found
    local -a files
    files=("$dir"/**/*.swift(N))
    if (( ${#files} == 0 )); then
        echo "검사할 Swift 파일이 없습니다: $dir"
        return 1
    fi
    found=$(CUECARD_BANNED="$BANNED" LC_ALL=C awk '
        # // 뒤의 주석을 뗀다. 주소에 들어 있는 :// 는 그대로 둔다.
        function code_of(s,    out, i) {
            out = ""
            while ((i = index(s, "//")) > 0) {
                if (i > 1 && substr(s, i - 1, 1) == ":") { out = out substr(s, 1, i + 1); s = substr(s, i + 2); continue }
                return out substr(s, 1, i - 1)
            }
            return out s
        }
        function add(what) { hit = hit (hit == "" ? "" : ", ") what }
        BEGIN { n = split(ENVIRON["CUECARD_BANNED"], banned, "\n") }
        {
            code = code_of($0); hit = ""
            name = FILENAME; sub(/.*\//, "", name)
            for (k = 1; k <= n; k++) if (banned[k] != "" && index(code, banned[k]) > 0) add(banned[k])
            # 파일 고르는 창은 녹화 숨김으로 띄우는 두 파일에서만 쓴다.
            if (index(code, "NSOpenPanel") > 0 && name != "AppState.swift" && name != "ScriptLibrary.swift") add("NSOpenPanel")
            # 창을 일부러 녹화에 보이게 하는 코드는 점검용 두 파일에서만 쓴다.
            if (code ~ /sharingType[ \t]*=[ \t]*\.read(Only|Write)/ && name != "Preflight.swift" && name != "CuePanel.swift") add("sharingType = .readOnly")
            if (hit != "") { bad = 1; line = $0; sub(/^[ \t]+/, "", line); printf "  %s:%d: [%s]  %s\n", FILENAME, FNR, hit, line }
        }
        END { exit bad }
    ' "${files[@]}") || {
        echo "금지된 코드가 있습니다. 녹화에 찍히는 창을 만들거나 소리를 낼 수 있습니다:"
        print -r -- "$found"
        echo "NSOpenPanel 은 AppState.swift·ScriptLibrary.swift 에서만, sharingType = .readOnly 는 Preflight.swift·CuePanel.swift 에서만 쓸 수 있습니다."
        echo "금지 목록 검사 실패"
        return 1
    }
}

# errors_in <기록 파일> <찾을 말>: 기록에서 오류 줄만 뽑는다. 색 코드는 떼고, 같은 줄은 한 번만 보여 준다.
errors_in() {
    LC_ALL=C sed -E $'s/\x1b\\[[0-9;]*m//g' "$1" | grep -E "$2" | grep -v -E "^[[:space:]]" | sort -u | head -30
}

if [[ "$1" == "lint" ]]; then
    lint "${2:-Sources/CueCard}"
    echo "금지 목록 검사 통과"
    exit 0
elif [[ -n "$1" ]]; then
    echo "쓰는 법: ./build.sh  또는  ./build.sh lint"
    exit 64
fi

lint Sources/CueCard
echo "1/4 금지 목록 검사 통과"

# MARK: 2. 시험
if [[ "$SKIP_TESTS" == "1" ]]; then
    echo "2/4 시험 건너뜀 (SKIP_TESTS=1)"
else
    if ! swift test > .test-log.txt 2>&1; then
        errors_in .test-log.txt "error:|failed"
        echo "시험 실패 (전체 기록: .test-log.txt)"
        exit 1
    fi
    echo "2/4 시험 통과"
fi

# MARK: 3. 컴파일
# 컴파일이 실패하면 예전 실행 파일로 앱을 묶지 않고 멈춘다.
if ! swift build -c release > .build-log.txt 2>&1; then
    errors_in .build-log.txt "error:"
    echo "빌드 실패 (전체 기록: .build-log.txt)"
    exit 1
fi
echo "3/4 컴파일 끝"

# MARK: 4. 앱 묶기
# 경로는 모두 그대로 적는다(변수로 만들지 않는다). 있던 파일은 덮어쓴다.
VERSION=$(cat Packaging/VERSION)
BUILD=$(date +%Y%m%d%H%M)
mkdir -p build/CueCard.app/Contents/MacOS build/CueCard.app/Contents/Resources
# 켜져 있는 앱의 파일을 그 자리에서 덮어쓰면 앱이 죽을 수 있어, 옆에 복사한 뒤 이름을 바꿔 끼운다.
cp -f .build/release/CueCard build/CueCard.new
mv -f build/CueCard.new build/CueCard.app/Contents/MacOS/CueCard
cp -f Packaging/AppIcon.icns build/CueCard.app/Contents/Resources/AppIcon.icns
# 예시 대본. 앱은 이 파일을 경로로 찾으므로(ScriptLibrary.swift) 한글 이름이 어떤 꼴로 저장되든 괜찮다.
cp -f "Examples/예시 대본.txt" "build/CueCard.app/Contents/Resources/예시 대본.txt"
cp -f "Examples/Sample Script.txt" "build/CueCard.app/Contents/Resources/Sample Script.txt"
cp -f "Examples/サンプル台本.txt" "build/CueCard.app/Contents/Resources/サンプル台本.txt"
cp -f "Examples/示例脚本.txt" "build/CueCard.app/Contents/Resources/示例脚本.txt"
# Finder 에 보이는 이름. 한국어에서만 '큐카드'이고 나머지는 CueCard 다.
mkdir -p build/CueCard.app/Contents/Resources/ko.lproj
cp -f Packaging/ko.lproj/InfoPlist.strings build/CueCard.app/Contents/Resources/ko.lproj/InfoPlist.strings
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Packaging/Info.plist > build/CueCard.app/Contents/Info.plist
printf 'APPL????' > build/CueCard.app/Contents/PkgInfo
# 점검 도구는 앱 옆에 둔다. 점검.command 가 이 자리에서 찾는다.
cp -f .build/release/cuecard-verify build/cuecard-verify.new
mv -f build/cuecard-verify.new build/cuecard-verify
# 내 컴퓨터용 임시 서명
if ! codesign --force -s - build/CueCard.app 2>/dev/null; then
    echo "서명 실패"
    exit 1
fi
echo "4/4 앱 묶기 끝"
echo "완성: $PWD/build/CueCard.app (v$VERSION)"
