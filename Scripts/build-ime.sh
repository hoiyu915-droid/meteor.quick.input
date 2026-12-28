#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=en_US.UTF-8
source Scripts/sign-code.sh
identity=$(meteor_signing_identity)
mkdir -p Build
python3 Scripts/build_dictionary.py Build
clang -fobjc-arc Scripts/icon.m -framework Cocoa -o Build/icon
Build/icon
iconutil --convert icns Build/Flow.iconset -o Build/Flow.icns
work="${FLOWQUICK_BUILD:-${TMPDIR%/}/FlowQuick-Build}"
mkdir -p "$work"
app="$work/FlowQuick.app"
python3 Scripts/bundle.py "$app" ime
cp Build/Quick.tsv Build/Variants.tsv Build/Associations.tsv Build/dictionary.json Data/english.txt Data/*LICENSE.txt Build/Flow.icns Build/QuickTemplate.tiff Mac/使用說明.html "$app/Contents/Resources/"
clang++ -std=c++17 -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter -mmacosx-version-min=12.0 -arch arm64 -arch x86_64 Engine/Quick.cpp Mac/Common.mm Mac/Personal.mm Mac/InputMethod.mm -framework InputMethodKit -framework Cocoa -framework Carbon -o "$app/Contents/MacOS/FlowQuick"
plutil -lint "$app/Contents/Info.plist"
meteor_sign_code "$app" "$identity" local.flowquick.inputmethod.FlowQuick
"$app/Contents/MacOS/FlowQuick" --check
