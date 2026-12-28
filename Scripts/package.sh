#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=en_US.UTF-8
source Scripts/sign-code.sh
identity=$(meteor_signing_identity)
work="${FLOWQUICK_BUILD:-${TMPDIR%/}/FlowQuick-Build}"
installer='速成連打・試打與安裝.app'
name='速成連打-1.3.3'
app="$work/$installer"
ime="$app/Contents/Resources/FlowQuick.app"
codesign --verify --deep --strict --verbose=2 "$app"
codesign --verify --deep --strict --verbose=2 "$ime"
if [[ "$identity" != - ]]; then
    for bundle in "$app" "$ime"; do
        /usr/bin/codesign --verify --all-architectures --strict \
            -R="certificate leaf = H\"$identity\"" "$bundle" || {
            echo "安裝包的簽署與本機設定不符，請重新建置輸入法和試打器。" >&2
            exit 2
        }
    done
fi
diff -qr "$ime" "$work/FlowQuick.app"
cmp Mac/使用說明.html "$ime/Contents/Resources/使用說明.html"
for bundle in "$app" "$ime"; do
    [ "$(plutil -extract CFBundleShortVersionString raw "$bundle/Contents/Info.plist")" = '1.3.3' ]
    [ "$(plutil -extract CFBundleVersion raw "$bundle/Contents/Info.plist")" = '141' ]
done
release=$(mktemp -d "$work/Release.XXXXXX")
mkdir -p "$release/contents" "$release/mount" "$release/verification" 交付
ditto "$app" "$release/contents/$installer"
cp Mac/使用說明.html "$release/contents/"
hdiutil create -quiet -volname '速成連打 1.3' -fs HFS+ -srcfolder "$release/contents" -format UDZO "$release/$name.dmg"
hdiutil verify -quiet "$release/$name.dmg"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$release/mount" "$release/$name.dmg"
trap 'hdiutil detach -quiet "$release/mount"' EXIT
copy="$release/mount/$installer"
codesign --verify --deep --strict --verbose=2 "$copy"
codesign --verify --deep --strict --verbose=2 "$copy/Contents/Resources/FlowQuick.app"
diff -qr "$app/Contents" "$copy/Contents"
cmp "$release/mount/使用說明.html" Mac/使用說明.html
"$copy/Contents/MacOS/FlowQuickSetup" --render "$release/verification"
"$copy/Contents/Resources/FlowQuick.app/Contents/MacOS/FlowQuick" --check
hdiutil detach -quiet "$release/mount"
trap - EXIT
cp "$release/$name.dmg" "交付/$name.dmg"
cmp "$release/$name.dmg" "交付/$name.dmg"
cp Mac/使用說明.html 交付/
cp Build/Snapshots/preview.png 交付/試打視窗.png
cp Build/Snapshots/association-light.png 交付/聯想字.png
cp Build/Snapshots/variant.png 交付/易混字根.png
cp Build/Snapshots/phrases.png 交付/管理個人詞組.png
cp Build/Snapshots/comma.png 交付/全半形標點.png
cp Build/Snapshots/brackets.png 交付/常用括號.png
cp Build/Snapshots/m-light.png 交付/單碼候選.png
cp Build/Snapshots/onm-light.png 交付/漏碼辨認.png
cp Build/Snapshots/qojd-learned.png 交付/挑字學習結果.png
python3 - <<'PY'
import hashlib, subprocess, zipfile
from pathlib import Path
folder=Path('交付')
archive=folder/'速成連打-1.3.3-原始碼.zip'
roots=['README.md','.gitignore','.gitattributes','Engine','Data','Mac','Scripts','Tests','docs']
if Path('.git').exists():
    names=subprocess.check_output(['git','ls-files','-z','--',*roots]).split(b'\0')
    files=[Path(n.decode('utf-8')) for n in names if n]
else:
    # A fresh GitHub source archive has no .git directory.
    files=[Path(p) for p in roots[:3]]+[f for d in roots[3:] for f in sorted(Path(d).rglob('*'))
           if f.is_file() and f.name!='.DS_Store' and '__pycache__' not in f.parts]
for f in files:
    if not f.is_file() or f.is_symlink() or f.suffix not in {
        '.md','.png','.tsv','.occ','.txt','.mm','.m','.h','.cpp','.hpp','.sh','.py','.html'
    } and str(f) not in roots[1:3]:
        raise SystemExit('Unexpected source file: '+str(f))
for required in ['Data/variants.tsv','Data/associations.tsv','Scripts/sign-code.sh']:
    if Path(required) not in files: raise SystemExit('Missing source file: '+required)
with zipfile.ZipFile(archive,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=9) as z:
    for p in files: z.write(p,'FlowQuick-1.3.3/'+str(p))
with zipfile.ZipFile(archive) as z:
    assert z.testzip() is None and len(z.namelist())==len(files)
    for p in files: assert z.read('FlowQuick-1.3.3/'+str(p))==p.read_bytes()
checks=[]
for item in sorted(folder.iterdir()):
    if item.is_file() and item.suffix in ('.dmg','.zip','.png','.html'):
        checks.append(hashlib.sha256(item.read_bytes()).hexdigest()+'  '+item.name)
(folder/'SHA256SUMS.txt').write_text('\n'.join(checks)+'\n')
print('PASS verified disk image and source archive',len(files),'source files.')
PY
