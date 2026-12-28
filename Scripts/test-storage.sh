#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=en_US.UTF-8
sandbox=$(mktemp -d "${TMPDIR%/}/FlowQuick-Preferences.XXXXXX")
trap 'rm -rf "$sandbox"' EXIT
app="$sandbox/Test.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
cp Build/Quick.tsv Build/Variants.tsv Build/Associations.tsv Data/english.txt "$app/Resources"
python3 - "$app/Info.plist" <<'PY'
import plistlib,sys,uuid
with open(sys.argv[1],"wb") as f:
    plistlib.dump(dict(CFBundleIdentifier='local.flowquick.PrefsTest.'+uuid.uuid4().hex,
        CFBundlePackageType='APPL',CFBundleExecutable='Test',CFBundleVersion='1',LSUIElement=True),f)
PY
clang++ -std=c++17 -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter -mmacosx-version-min=12.0 \
    Engine/Quick.cpp Mac/Common.mm Mac/Personal.mm Tests/persistence.mm Tests/modes.mm \
    -framework Cocoa -framework Carbon -framework InputMethodKit -o "$app/MacOS/Test"
codesign -s - --timestamp=none "$sandbox/Test.app"
for step in once teach reload delete-rank verify; do "$app/MacOS/Test" "$step"; done
