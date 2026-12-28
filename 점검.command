#!/bin/zsh
# 큐카드 창이 녹화에 안 잡히는지 점검합니다. 더블클릭하면 터미널에서 실행됩니다.
# 큐카드를 켜 둔 채로 실행하세요. 무늬가 떠 있는 10초 동안 OBS 미리보기를 직접 볼 수 있습니다.
cd "$(dirname "$0")" || exit 2

if [[ -x build/cuecard-verify ]]; then
    build/cuecard-verify --hold 10
    code=$?
else
    echo "점검 도구(build/cuecard-verify)가 없습니다."
    echo "먼저 이 폴더에서 ./build.sh 를 실행해 주세요."
    code=2
fi

echo
# 터미널에서 열었을 때만 글쇠를 기다린다 (창이 바로 닫히지 않게).
if [[ -t 0 ]]; then
    echo "아무 키나 누르면 끝납니다."
    read -k 1 -s
fi
exit $code
