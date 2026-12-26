#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=en_US.UTF-8
work="${FLOWQUICK_BUILD:-${TMPDIR%/}/FlowQuick-Build}"
setup="$work/速成連打・試打與安裝.app"
python3 Scripts/bundle.py "$setup" setup
cp Build/Flow.icns "$setup/Contents/Resources/"
ditto "$work/FlowQuick.app" "$setup/Contents/Resources/FlowQuick.app"
clang++ -std=c++17 -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter -mmacosx-version-min=12.0 -arch arm64 -arch x86_64 Engine/Quick.cpp Mac/Common.mm Mac/Personal.mm Mac/Install.mm Mac/Preview.mm -framework Cocoa -framework Carbon -framework Security -o "$setup/Contents/MacOS/FlowQuickSetup"
codesign --force --sign - --timestamp=none "$setup"
codesign --verify --deep --strict --verbose=2 "$setup"
mkdir -p Build/Snapshots
"$setup/Contents/MacOS/FlowQuickSetup" --render "$PWD/Build/Snapshots"
