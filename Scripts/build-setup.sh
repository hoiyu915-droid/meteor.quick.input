#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=en_US.UTF-8
source Scripts/sign-code.sh
identity=$(meteor_signing_identity)
work="${FLOWQUICK_BUILD:-${TMPDIR%/}/FlowQuick-Build}"
setup="$work/速成連打・試打與安裝.app"
if [[ "$identity" != - ]]; then
    /usr/bin/codesign --verify --all-architectures --deep --strict \
        -R="identifier \"local.flowquick.inputmethod.FlowQuick\" and certificate leaf = H\"$identity\"" \
        "$work/FlowQuick.app" || {
        echo "輸入法的簽署與本機設定不符，請先重新執行 Scripts/build-ime.sh。" >&2
        exit 2
    }
fi
python3 Scripts/bundle.py "$setup" setup
cp Build/Flow.icns "$setup/Contents/Resources/"
ditto "$work/FlowQuick.app" "$setup/Contents/Resources/FlowQuick.app"
clang++ -std=c++17 -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter -mmacosx-version-min=12.0 -arch arm64 -arch x86_64 Engine/Quick.cpp Mac/Common.mm Mac/Personal.mm Mac/Install.mm Mac/Preview.mm -framework Cocoa -framework Carbon -framework Security -o "$setup/Contents/MacOS/FlowQuickSetup"
meteor_sign_code "$setup" "$identity" local.flowquick.Setup
mkdir -p Build/Snapshots
"$setup/Contents/MacOS/FlowQuickSetup" --render "$PWD/Build/Snapshots"
