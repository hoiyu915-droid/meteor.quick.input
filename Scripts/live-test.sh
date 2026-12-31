#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
    --interactive|--phrases|--punctuation|--quotes|--associations|--shift|--modifiers) [[ "$#" == 1 ]] || exit 2 ;;
    *) echo '用法　Scripts/live-test.sh --interactive、--phrases、--punctuation、--quotes、--associations、--shift 或 --modifiers' >&2
       exit 2 ;;
esac
export LC_ALL=en_US.UTF-8
work="${FLOWQUICK_BUILD:-${TMPDIR%/}/FlowQuick-Build}"
clang++ -std=c++17 -fobjc-arc -mmacosx-version-min=12 -O2 Mac/Install.mm Tests/control.mm -framework Cocoa -framework Carbon -framework Security -o Build/control
probe="$work/IntegrationCheck.app"
python3 Scripts/bundle.py "$probe" probe
cp Build/Flow.icns "$probe/Contents/Resources/"
clang++ -std=c++17 -O2 -fobjc-arc -mmacosx-version-min=12.0 Mac/Install.mm Tests/probe.mm -framework Cocoa -framework Carbon -framework Security -o "$probe/Contents/MacOS/IntegrationCheck"
codesign -f -s - --timestamp=none "$probe"
original=$(Build/control | sed -n 's/^current=//p')
[ -n "$original" ] || exit 2
restore_original() {
    local current
    current=$(Build/control | sed -n 's/^current=//p')
    if [[ "$current" == local.flowquick.inputmethod.* && "$current" != "$original" ]]; then
        Build/control restore "$original"
    fi
}
trap restore_original EXIT
"$probe/Contents/MacOS/IntegrationCheck" "$@" | tee "Build/live-${1#--}.log"
