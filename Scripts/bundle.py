#!/usr/bin/env python3
import plistlib, sys
from pathlib import Path
target = Path(sys.argv[1])
kind = sys.argv[2]
mainID = 'local.flowquick.inputmethod.FlowQuick'
mode = mainID+'.Quick'
names = {
    'ime': (mainID, 'FlowQuick', '速成連打'),
    'setup': ('local.flowquick.Setup', 'FlowQuickSetup', '速成連打・試打與安裝'),
    'probe': ('local.flowquick.IntegrationCheck','IntegrationCheck','速成連打・驗證')
}
bundle,exe,title=names[kind]
info = {
    'CFBundleIdentifier':bundle, 'CFBundleName':title, 'CFBundleDisplayName':title,
    'CFBundleExecutable':exe, 'CFBundlePackageType':'APPL', 'CFBundleInfoDictionaryVersion':'6.0',
    'NSPrincipalClass':'NSApplication', 'CFBundleDevelopmentRegion':'zh-Hant',
    'CFBundleVersion':'120', 'CFBundleShortVersionString':'1.2.0', 'LSMinimumSystemVersion':'12.0',
    'NSHighResolutionCapable':True, 'CFBundleIconFile':'Flow.icns', 'LSHasLocalizedDisplayName':True,
    'LSApplicationCategoryType':'public.app-category.utilities',
}
if kind=='ime':
    info.update({
        'LSUIElement':True,'CFBundleSignature':'FQck',
        'InputMethodConnectionName':mainID+'_Connection',
        'InputMethodServerControllerClass':'SQInputController',
        'TISInputSourceID':mainID, 'TISIntendedLanguage':'zh-Hant', 'TICapsLockLanguageSwitchCapable':True,
        'tsInputMethodIconFileKey':'QuickTemplate.tiff',
        'tsInputMethodCharacterRepertoireKey':['Hant','Han','Latn'],
        'ComponentInputModeDict':{
           'tsInputModeListKey':{mode:{
                'TISIntendedLanguage':'zh-Hant','tsInputModeCharacterRepertoireKey':['Hant','Han','Latn'],
                'tsInputModeDefaultStateKey':True, 'tsInputModeIsVisibleKey':True,
                'tsInputModeScriptKey':'smTradChinese','tsInputModePrimaryInScriptKey':True,
                'tsInputModeMenuIconFileKey':'QuickTemplate.tiff','tsInputModePaletteIconFileKey':'QuickTemplate.tiff',
                'tsInputModeAlternateMenuIconFileKey':'QuickTemplate.tiff'}},
           'tsVisibleInputModeOrderedArrayKey':[mode]
        }
    })
if kind=='probe': info.update(LSUIElement=True)
(target/'Contents/MacOS').mkdir(parents=True,exist_ok=True)
res=target/'Contents/Resources'
res.mkdir(parents=True,exist_ok=True)
with open(target/'Contents/Info.plist','wb') as f: plistlib.dump(info,f)
for locale in ('en','zh-Hant','zh-Hant-HK','zh-Hant-TW','zh-Hans'):
    d=res/(locale+'.lproj')
    d.mkdir(exist_ok=True)
    text=f'CFBundleName = "{title}";\nCFBundleDisplayName = "{title}";\n'
    if kind=='ime':
        text+=f'"{mode}" = "{title}";\n"{mainID}" = "{title}";\n'
    (d/'InfoPlist.strings').write_text(text,encoding='utf-8')
