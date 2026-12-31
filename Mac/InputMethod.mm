#import <InputMethodKit/InputMethodKit.h>
#import "Common.h"
#include <exception>

using namespace quick;
static const NSRange currentSelection={NSNotFound,NSNotFound};

// Read the current layout and the enabled keyboard sources. Never register,
// enable or remove a source from this menu. TIS IDs may contain the mode ID
// as well as the bundle ID, so use the actual ID for selection.
static id SQSourceValue(id source,CFStringRef key) {
    return source?(__bridge id)TISGetInputSourceProperty((__bridge TISInputSourceRef)source,key):nil;
}
static NSArray *SQSelectableKeyboards(NSArray *enabled,id (*value)(id,CFStringRef)) {
    // A cached mode can still be marked enabled after removal of its parent.
    // TIS requires both for selection. The parent itself is not a menu row.
    NSMutableSet *parents=[NSMutableSet set];
    for(id source in enabled) {
        if([value(source,kTISPropertyInputSourceType) isEqual:(__bridge id)kTISTypeKeyboardInputMethodModeEnabled]) {
            NSString *bundle=value(source,kTISPropertyBundleID);
            if(bundle.length) [parents addObject:bundle];
        }
    }
    NSMutableArray *choices=[NSMutableArray array];
    for(id source in enabled) {
        if(![value(source,kTISPropertyInputSourceIsSelectCapable) boolValue]) continue;
        if([value(source,kTISPropertyInputSourceType) isEqual:(__bridge id)kTISTypeKeyboardInputMode] &&
           ![parents containsObject:value(source,kTISPropertyBundleID)]) continue;
        [choices addObject:source];
    }
    return choices;
}
static NSArray *SQKeyboards() {
    NSDictionary *filter=@{(__bridge NSString *)kTISPropertyInputSourceCategory:(__bridge NSString *)kTISCategoryKeyboardInputSource,
                           (__bridge NSString *)kTISPropertyInputSourceIsEnabled:@YES};
    NSArray *enabled=CFBridgingRelease(TISCreateInputSourceList((__bridge CFDictionaryRef)filter,false));
    return SQSelectableKeyboards(enabled,SQSourceValue);
}
static NSDictionary *SQSourceInfo(id source) {
    NSString *identifier=SQSourceValue(source,kTISPropertyInputSourceID);
    if(!identifier.length) return nil;
    return @{@"id":identifier,@"name":SQSourceValue(source,kTISPropertyLocalizedName)?:identifier,
             @"ours":@([SQSourceValue(source,kTISPropertyBundleID) isEqual:SQ_BUNDLE])};
}
static NSString *SQOtherGlyph(NSDictionary *source) {
    if([source[@"id"] isEqual:@"com.apple.keylayout.ABC"]) return @"A";
    NSString *name=source[@"name"];
    if(!name.length) return @"⌨";
    NSString *letter=[name substringWithRange:[name rangeOfComposedCharacterSequenceAtIndex:0]];
    return [@[@"中",@"英",@"速",@"A"] containsObject:letter]?@"⌨":letter;
}

// Both the system input menu and the status item use the same settings.
// The independent menu also works on ABC, where there is no IMK client.
enum SQOption : NSInteger {
    SQLeftShift=1,SQMixed,SQCorrection,SQVariants,SQMissing,SQExtensions,SQAssociations,
    SQLearning,SQPhrases,SQSpace,SQStyle,SQControl
};
static void SQAppendOptions(NSMenu *m,SQModel *model,id target) {
    auto option=^(NSString *title,SQOption key,BOOL on) {
        NSMenuItem *item=[m addItemWithTitle:title action:@selector(changeOption:) keyEquivalent:@""];
        item.tag=key; item.target=target; item.state=on?NSControlStateValueOn:NSControlStateValueOff;
    };
    option(@"左 Shift 切換中英文",SQLeftShift,model.leftShiftEnabled);
    option(@"Ctrl 切換中英文",SQControl,model.controlEnabled);
    option(@"中英混打",SQMixed,model->state->mixed);
    option(@"近鍵建議",SQCorrection,model->state->correction);
    option(@"易混字根",SQVariants,model->state->variants);
    option(@"漏碼辨認",SQMissing,model->state->missing);
    option(@"延伸字詞",SQExtensions,model->state->extensions);
    option(@"聯想字",SQAssociations,model->state->associations);
    [m addItem:NSMenuItem.separatorItem];
    option(@"常用字詞置前",SQLearning,model->state->learning);
    option(@"學習個人詞組",SQPhrases,model->state->learnPhrases);
    [m addItem:NSMenuItem.separatorItem];
    option(@"空白選首項（關閉時翻頁）",SQSpace,model->state->spaceSelectsFirst);
    option(@"經典灰框候選窗",SQStyle,model.classic);
}
static BOOL SQToggleOption(SQModel *model,id sender) {
    // InputMethodKit wraps its command in a dictionary. AppKit passes the item.
    id item=[sender isKindOfClass:NSDictionary.class]?sender[kIMKCommandMenuItemName]:sender;
    if(!model || ![item isKindOfClass:NSMenuItem.class]) return NO;
    auto &s=*model->state;
    switch([item tag]) {
        case SQLeftShift: model.leftShiftEnabled=!model.leftShiftEnabled; break;
        case SQControl: model.controlEnabled=!model.controlEnabled; break;
        case SQMixed: s.mixed=!s.mixed; break;
        case SQCorrection: s.correction=!s.correction; break;
        case SQVariants: s.variants=!s.variants; break;
        case SQMissing: s.missing=!s.missing; break;
        case SQExtensions: s.extensions=!s.extensions; break;
        case SQAssociations: s.associations=!s.associations; break;
        case SQLearning: s.learning=!s.learning; break;
        case SQPhrases: s.clearTrials(); s.learnPhrases=!s.learnPhrases; break;
        case SQSpace: s.spaceSelectsFirst=!s.spaceSelectsFirst; break;
        case SQStyle: model.classic=!model.classic; break;
        default: return NO;
    }
    [model cancelModifierTap];
    [model saveSettings]; s.refresh();
    return YES;
}
static void SQOpenHelp() {
    NSURL *help=[NSBundle.mainBundle URLForResource:@"使用說明" withExtension:@"html"];
    if(help) [NSWorkspace.sharedWorkspace openURL:help];
}

@interface SQInputController : IMKInputController
@property(nonatomic,readonly) SQModel *model;
- (void)changeLatin:(id)sender;
- (void)changeOption:(id)sender;
@end
@interface SQModeIndicator : NSObject <NSMenuDelegate>
@property(nonatomic,weak) SQInputController *controller;
@property(nonatomic,weak) SQInputController *menuController;
@property(nonatomic,strong) NSStatusItem *item;
@property(nonatomic,strong) SQModel *preferences;
@property(nonatomic,copy) NSString *label;
- (void)start;
- (void)activate:(SQInputController *)controller;
- (void)deactivate:(SQInputController *)controller;
- (void)refresh;
- (BOOL)enabled;
- (void)setEnabled:(BOOL)enabled;
@end
static SQModeIndicator *modeIndicator;

@implementation SQModeIndicator
- (BOOL)enabled { return ![NSUserDefaults.standardUserDefaults boolForKey:@"HideModeIndicator"]; }
- (void)setEnabled:(BOOL)enabled {
    [NSUserDefaults.standardUserDefaults setBool:!enabled forKey:@"HideModeIndicator"];
    [self refresh];
}
- (BOOL)systemMenuHidden {
    // The user controls this in Keyboard settings. Never change another
    // process's preferences. An unknown preference keeps the standard layout.
    id visible=CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("visible"),CFSTR("com.apple.TextInputMenu")));
    return [visible isKindOfClass:NSNumber.class] && ![visible boolValue];
}
- (NSDictionary *)currentSource {
    return SQSourceInfo(CFBridgingRelease(TISCopyCurrentKeyboardInputSource()));
}
- (NSArray<NSDictionary *> *)availableSources {
    NSMutableArray *choices=[NSMutableArray array];
    for(id source in SQKeyboards()) {
        NSDictionary *entry=SQSourceInfo(source);
        if(entry) [choices addObject:entry];
    }
    return choices;
}
- (BOOL)selectSourceID:(NSString *)identifier {
    for(id source in SQKeyboards()) {
        if([SQSourceValue(source,kTISPropertyInputSourceID) isEqual:identifier])
            return TISSelectInputSource((__bridge TISInputSourceRef)source)==noErr;
    }
    return NO;
}
- (void)changeSource:(NSMenuItem *)sender {
    NSString *identifier=sender.representedObject;
    if(![identifier isKindOfClass:NSString.class] || !identifier.length) return;
    // Re-resolve after menu tracking. A layout can disappear while it is open.
    if(![identifier isEqual:self.currentSource[@"id"]] && ![self selectSourceID:identifier]) NSBeep();
    [self refresh];
}
- (SQModel *)settingsModel {
    SQModel *active=self.controller.model;
    if(active && [self.currentSource[@"ours"] boolValue]) return active;
    if(!_preferences) _preferences=[[SQModel alloc] initWithPersistence:YES];
    else [_preferences syncSettings];
    return _preferences;
}
- (void)changeOption:(id)sender {
    SQInputController *active=self.controller;
    if(active && [self.currentSource[@"ours"] boolValue]) [active changeOption:sender];
    else SQToggleOption(self.settingsModel,sender);
}
- (void)changeLatin:(id)sender {
    if(self.menuController==self.controller && [self.currentSource[@"ours"] boolValue])
        [self.controller changeLatin:sender];
}
- (void)showVocabulary:(id)sender {
    SQModel *model=self.settingsModel;
    dispatch_async(dispatch_get_main_queue(),^{ SQManageVocabulary(model); });
}
- (void)showHelp:(id)sender { SQOpenHelp(); }
- (void)keyboardSettings:(id)sender {
    NSURL *url=[NSURL URLWithString:@"x-apple.systempreferences:com.apple.Keyboard-Settings.extension"];
    if(![NSWorkspace.sharedWorkspace openURL:url]) NSBeep();
}
- (void)menuNeedsUpdate:(NSMenu *)menu {
    [menu removeAllItems];
    NSDictionary *current=self.currentSource;
    self.menuController=self.controller;
    auto add=^(NSString *title,SEL action) {
        NSMenuItem *item=[menu addItemWithTitle:title action:action keyEquivalent:@""];
        item.target=self;
        return item;
    };
    for(NSDictionary *source in self.availableSources) {
        NSMenuItem *item=add(source[@"name"],@selector(changeSource:));
        item.representedObject=source[@"id"];
        if([source[@"id"] isEqual:current[@"id"]]) item.state=NSControlStateValueOn;
    }
    if(menu.numberOfItems) [menu addItem:NSMenuItem.separatorItem];
    SQModel *model=self.settingsModel;
    if([current[@"ours"] boolValue] && self.controller) {
        NSMenuItem *latin=add(@"英文直打　`",@selector(changeLatin:));
        latin.state=model->state->latin?NSControlStateValueOn:NSControlStateValueOff;
    }
    NSMenu *options=[[NSMenu alloc] initWithTitle:@"速成連打設定"];
    SQAppendOptions(options,model,self);
    add(options.title,NULL).submenu=options;
    add(@"管理個人詞組與排序…",@selector(showVocabulary:));
    [menu addItem:NSMenuItem.separatorItem];
    add(@"鍵盤設定…",@selector(keyboardSettings:));
    add(@"速成連打使用說明",@selector(showHelp:));
}
- (void)display:(NSString *)glyph {
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    // AppKit can remove its saved position when hiding an item. Retain just
    // our own position so switching to ABC doesn't undo the user's Cmd-drag.
    NSString *positionKey=@"NSStatusItem Preferred Position FlowQuickLanguage";
    if(!glyph) {
        if(_item.visible) {
            NSNumber *x=[prefs objectForKey:positionKey];
            if([x isKindOfClass:NSNumber.class]) [prefs setObject:x forKey:@"ModeIndicatorPosition"];
            _item.visible=NO;
        }
        return;
    }
    if(!_item.visible) {
        NSNumber *x=[prefs objectForKey:@"ModeIndicatorPosition"];
        if([x isKindOfClass:NSNumber.class]) [prefs registerDefaults:@{positionKey:x}];
    }
    if(!_item) {
        _item=[NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
        _item.autosaveName=@"FlowQuickLanguage";
        _item.menu=[[NSMenu alloc] initWithTitle:@"速成連打"];
        _item.menu.delegate=self;
        [self menuNeedsUpdate:_item.menu];
        _item.button.font=[NSFont systemFontOfSize:14 weight:NSFontWeightSemibold];
    }
    NSStatusBarButton *button=_item.button;
    NSString *name=self.label;
    button.title=glyph;
    button.toolTip=name;
    [button setAccessibilityLabel:name];
    if(!_item.visible) _item.visible=YES;
}
- (void)refresh {
    NSDictionary *current=self.currentSource;
    if(!self.enabled || !current) { [self display:nil]; return; }
    if([current[@"ours"] boolValue]) {
        SQModel *model=self.controller.model;
        BOOL latin=model && model->state->latin;
        self.label=latin?@"速成連打 · 英文直打":@"速成連打 · 中文模式";
        [self display:latin?@"英":@"中"];
    } else if(self.systemMenuHidden) {
        self.label=[current[@"name"] stringByAppendingString:@" · 速成連打選單"];
        [self display:SQOtherGlyph(current)];
    } else [self display:nil];
}
- (void)activate:(SQInputController *)controller {
    self.controller=controller;
    [self refresh];
}
- (void)deactivate:(SQInputController *)controller {
    // Ignore a late notification from the previous text field.
    if(self.controller!=controller) return;
    self.controller=nil;
    [self refresh];
}
- (void)sourceChanged:(NSNotification *)note {
    [self refresh];
}
- (void)start {
    [NSDistributedNotificationCenter.defaultCenter addObserver:self selector:@selector(sourceChanged:)
        name:(__bridge NSString *)kTISNotifySelectedKeyboardInputSourceChanged object:nil
        suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
    // Refresh after leaving System Settings, including when ABC stays active.
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(sourceChanged:)
        name:NSWorkspaceDidActivateApplicationNotification object:nil];
    [self refresh];
}
@end

@interface SQFloating : NSPanel
@end
@implementation SQFloating
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

@implementation SQInputController {
    SQFloating *_panel, *_modeHint;
    NSTextField *_modeLabel;
    NSUInteger _hintNumber;
    SQBar *_bar;
    NSVisualEffectView *_material;
    BOOL _changing;
    NSRange _associationCaret;
}
- (id)initWithServer:(IMKServer *)server delegate:(id)delegate client:(id)client {
    if((self=[super initWithServer:server delegate:delegate client:client])) {
        // A local integration-test host exercises the real system input method
        // without teaching its synthetic choices to the user's ranking store.
        NSString *host=[(id<IMKTextInput>)client bundleIdentifier];
        _model=[[SQModel alloc] initWithPersistence:![host isEqual:@"local.flowquick.IntegrationCheck"]];
    }
    return self;
}
- (NSUInteger)recognizedEvents:(id)sender {
    // With flagsChanged in the mask IMK no longer commits on outside
    // clicks for us. Observe the client's clicks and pass them through.
    return NSEventMaskKeyDown | NSEventMaskFlagsChanged |
           NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown;
}
- (void)activateServer:(id)client {
    [_model syncSettings];
    _model->state->reset();
    [self hidePalettes];
    _model->state->latin=false;
    [modeIndicator activate:self];
    [(id<IMKTextInput>)client overrideKeyboardWithKeyboardNamed:@"com.apple.keylayout.US"];
}
- (void)deactivateServer:(id)client {
    [self commitComposition:client];
    [self hidePalettes];
    _model->state->latin=false;
    [modeIndicator deactivate:self];
}
- (void)hidePalettes {
    [_panel orderOut:nil];
    [_modeHint orderOut:nil];
    if(_model && !_changing) _model->state->dismissAssociations();
}
// Check only the selection coordinates, never the client's document text.
// Some clients don't expose a range. Focus/commit callbacks still reset them.
- (void)checkAssociationCaret:(id<IMKTextInput>)client {
    if(!_model->state->associating() || _associationCaret.location==NSNotFound) return;
    NSRange now=[client selectedRange];
    if(now.location!=NSNotFound && !NSEqualRanges(now,_associationCaret)) {
        _model->state->reset();
        [self hidePalettes];
    }
}
- (void)inputControllerWillClose {
    [modeIndicator deactivate:self];
    [_model cancelModifierTap];
    [_modeHint orderOut:nil]; _modeHint=nil; _modeLabel=nil;
    [_panel orderOut:nil]; _panel=nil; _bar=nil; _material=nil;
    _model->state->reset();
    [super inputControllerWillClose];
}
- (void)showForClient:(id<IMKTextInput>)client {
    if(!_bar) {
        _bar=[[SQBar alloc] initWithFrame:NSMakeRect(0,0,600,72)];
        _panel=[[SQFloating alloc] initWithContentRect:_bar.bounds
            styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel
            backing:NSBackingStoreBuffered defer:NO];
        _panel.releasedWhenClosed=NO;
        _panel.opaque=NO; _panel.backgroundColor=NSColor.clearColor;
        _material=[[NSVisualEffectView alloc] initWithFrame:_bar.bounds];
        _material.material=NSVisualEffectMaterialPopover;
        _material.blendingMode=NSVisualEffectBlendingModeBehindWindow;
        _material.state=NSVisualEffectStateActive;
        _material.wantsLayer=YES;
        _material.layer.masksToBounds=YES;
        _bar.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
        [_material addSubview:_bar];
        _panel.contentView=_material; _panel.hasShadow=YES; _panel.hidesOnDeactivate=NO;
        _panel.becomesKeyOnlyIfNeeded=YES;
        _panel.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|
            NSWindowCollectionBehaviorFullScreenAuxiliary|NSWindowCollectionBehaviorTransient|
            NSWindowCollectionBehaviorIgnoresCycle;
        _panel.animationBehavior=NSWindowAnimationBehaviorNone;
        __weak SQInputController *weakSelf=self;
        _bar.onAction=^(NSInteger slot) { [weakSelf picked:slot]; };
    }
    [_bar displayState:_model];
    _material.layer.cornerRadius=_model.classic?0:10;
    [self positionPanel:_panel client:client size:NSMakeSize(_bar.desiredWidth,_bar.desiredHeight)];
    [_bar layoutSubtreeIfNeeded]; [_panel orderFrontRegardless];
}
- (void)positionPanel:(SQFloating *)panel client:(id<IMKTextInput>)client size:(NSSize)size {
    NSRect line=NSZeroRect;
    [client attributesForCharacterIndex:0 lineHeightRectangle:&line];
    if((line.origin.x==0 && line.origin.y==0 && line.size.height==0) ||
       !isfinite(line.origin.x) || !isfinite(line.origin.y)) line.origin=NSEvent.mouseLocation;
    NSScreen *screen=NSScreen.mainScreen;
    for(NSScreen *s in NSScreen.screens) if(NSPointInRect(line.origin,s.frame)) { screen=s; break; }
    NSRect bounds=NSInsetRect(screen.visibleFrame,4,4);
    const CGFloat width=MIN(size.width,NSWidth(bounds)), height=size.height;
    CGFloat x=MAX(NSMinX(bounds),MIN(line.origin.x,NSMaxX(bounds)-width));
    CGFloat y=NSMinY(line)-height-5;
    if(y<NSMinY(bounds)) y=NSMaxY(line)+5;
    y=MAX(NSMinY(bounds),MIN(y,NSMaxY(bounds)-height));
    panel.level=MAX(NSFloatingWindowLevel, (NSInteger)[client windowLevel]+1);
    [panel setFrame:NSMakeRect(round(x),round(y),width,height) display:YES];
}
// Separate from the fixed-width candidate bar. Never take focus or clicks.
- (void)showModeForClient:(id<IMKTextInput>)client {
    if(!_modeHint) {
        _modeHint=[[SQFloating alloc] initWithContentRect:NSMakeRect(0,0,80,30)
            styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel
            backing:NSBackingStoreBuffered defer:NO];
        _modeHint.releasedWhenClosed=NO;
        _modeHint.opaque=NO; _modeHint.backgroundColor=NSColor.clearColor;
        _modeHint.hasShadow=YES; _modeHint.ignoresMouseEvents=YES;
        _modeHint.hidesOnDeactivate=NO; _modeHint.animationBehavior=NSWindowAnimationBehaviorNone;
        _modeHint.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|
            NSWindowCollectionBehaviorFullScreenAuxiliary|NSWindowCollectionBehaviorTransient|
            NSWindowCollectionBehaviorIgnoresCycle;
        NSVisualEffectView *effect=[[NSVisualEffectView alloc] initWithFrame:_modeHint.contentView.bounds];
        effect.material=NSVisualEffectMaterialPopover; effect.state=NSVisualEffectStateActive;
        effect.wantsLayer=YES; effect.layer.cornerRadius=9; effect.layer.masksToBounds=YES;
        _modeHint.contentView=effect;
        _modeLabel=[NSTextField labelWithString:@""];
        _modeLabel.font=[NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
        _modeLabel.frame=NSMakeRect(2,6,76,18); _modeLabel.alignment=NSTextAlignmentCenter;
        [effect addSubview:_modeLabel];
    }
    _modeLabel.stringValue=_model->state->latin?@"英文直打":@"中文速成";
    [self positionPanel:_modeHint client:client size:NSMakeSize(80,30)];
    [_modeHint orderFrontRegardless];
    const NSUInteger number=++_hintNumber;
    __weak SQInputController *weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,650*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        SQInputController *owner=weakSelf;
        if(owner && owner->_hintNumber==number) [owner->_modeHint orderOut:nil];
    });
}
- (void)apply:(const Result &)result to:(id<IMKTextInput>)client {
    if(!client) return;
    _changing=YES;
    @try {
        if(!result.insert.empty()) [client insertText:SQText(result.insert) replacementRange:currentSelection];
        if(!_model->state->raw.empty()) {
            NSString *mark=SQText(_model->state->marked());
            [client setMarkedText:mark selectionRange:NSMakeRange(mark.length,0) replacementRange:currentSelection];
            [self showForClient:client];
        } else if(_model->state->associating()) {
            _associationCaret=[client selectedRange];
            [self showForClient:client];
        } else {
            if(result.cancelled) {
                [client setMarkedText:@"" selectionRange:NSMakeRange(0,0) replacementRange:currentSelection];
            }
            [self hidePalettes];
        }
    } @finally { _changing=NO; }
}
- (void)picked:(NSInteger)slot {
    [_model cancelModifierTap];
    [self checkAssociationCaret:self.client];
    if(!_model->state->raw.empty() || _model->state->associating()) {
        Result r=slot<0 ? [_model input:slot==-1?"previous":"next"] :
            [_model pick:_model->state->page()*9+slot];
        [self apply:r to:self.client];
    }
}
- (BOOL)handleEvent:(NSEvent *)event client:(id)sender {
    if(_changing || !_model || !event || !sender) return NO;
    const BOOL tapped=[_model observeModifierTap:event];
    if(event.type==NSEventTypeFlagsChanged) {
        if(tapped) {
            [self apply:[_model input:"modifierTap"] to:sender];
            [modeIndicator activate:self];
            [self showModeForClient:sender];
        }
        return NO;
    }
    if(_modeHint.isVisible) [_modeHint orderOut:nil];
    if(event.type==NSEventTypeLeftMouseDown || event.type==NSEventTypeRightMouseDown ||
       event.type==NSEventTypeOtherMouseDown) {
        [self commitComposition:sender];
        return NO;
    }
    if(event.type!=NSEventTypeKeyDown) return NO;
    [self checkAssociationCaret:sender];
    const std::string key=SQKey(event);
    if(key.empty()) {
        if(_model->state->punctuating()) [self commitComposition:sender];
        if(_model->state->associating()) { _model->state->reset(); [self hidePalettes]; }
        _model->state->breakSequence();
        return NO;
    }
    const bool wasAssociating=_model->state->associating();
    const bool wasEnglish=_model->state->latin;
    const Result r=[_model input:key];
    if(!r.handled) {
        if(wasAssociating) [self hidePalettes];
        return NO;
    }
    [self apply:r to:sender];
    if(wasEnglish!=_model->state->latin) [modeIndicator activate:self];
    return YES;
}
- (id)composedString:(id)sender { return SQText(_model->state->marked()); }
- (NSAttributedString *)originalString:(id)sender {
    return [[NSAttributedString alloc] initWithString:SQText(_model->state->raw)];
}
- (void)commitComposition:(id)sender {
    if(_changing || !_model) return;
    [_model cancelModifierTap];
    if(!_model->state->raw.empty()) {
        auto r=_model->state->finish();
        [self apply:r to:sender?:self.client];
    } else _model->state->reset();
    [self hidePalettes];
}
- (void)cancelComposition {
    [_model cancelModifierTap];
    if(_changing || !_model || (_model->state->raw.empty() && !_model->state->associating())) return;
    auto result=[_model input:"esc"];
    [self apply:result to:self.client];
}
- (NSMenu *)menu {
    NSMenu *m=[[NSMenu alloc] initWithTitle:@"速成連打"];
    auto option=^(NSString *title,SEL action,BOOL value) {
        NSMenuItem *item=[m addItemWithTitle:title action:action keyEquivalent:@""];
        item.state=value?NSControlStateValueOn:NSControlStateValueOff;
    };
    option(@"英文直打　`",@selector(changeLatin:),_model->state->latin);
    option(@"在選單列顯示中／英",@selector(changeIndicator:),modeIndicator.enabled);
    SQAppendOptions(m,_model,nil);
    [m addItem:NSMenuItem.separatorItem];
    [m addItemWithTitle:@"管理個人詞組與排序…" action:@selector(showVocabulary:) keyEquivalent:@""];
    [m addItemWithTitle:@"速成連打使用說明" action:@selector(showHelp:) keyEquivalent:@""];
    return m;
}
- (void)changeOption:(id)sender {
    if(!SQToggleOption(_model,sender)) return;
    if(!_model->state->raw.empty() || _model->state->associating()) [self showForClient:self.client];
    else [self hidePalettes];
}
- (void)changeLatin:(id)sender {
    [_model cancelModifierTap];
    auto r=[_model input:"`"];
    [self apply:r to:self.client];
    [modeIndicator activate:self];
}
- (void)changeIndicator:(id)sender { modeIndicator.enabled=!modeIndicator.enabled; }
- (void)showVocabulary:(id)sender {
    SQModel *model=_model;
    dispatch_async(dispatch_get_main_queue(),^{ SQManageVocabulary(model); });
}
- (void)showHelp:(id)sender { SQOpenHelp(); }
@end

int main(int argc,const char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        NSBundle *bundle=NSBundle.mainBundle;
        NSString *name=[bundle objectForInfoDictionaryKey:@"InputMethodConnectionName"];
        if(!name || ![bundle.bundleIdentifier isEqual:SQ_BUNDLE]) return 2;
        if(argc==2 && !strcmp(argv[1],"--check")) {
            try {
                auto &d=SQDictionary();
                auto next=d.associate("香港",{});
                auto example=d.associate("我們一起去",{});
                bool ok=NSClassFromString([bundle objectForInfoDictionaryKey:@"InputMethodServerControllerClass"])==SQInputController.class &&
                    d.suggest("onmk",{}).front().text=="今天" && d.suggest("hiao",{}).front().text=="我是" &&
                    d.suggest("opii",{}).front().text=="怎麼" && !next.empty() && next.front().text=="人" &&
                    !example.empty() && example.front().text=="吃";
                printf("%s %s, %zu keys\n",ok?"PASS":"FAIL",bundle.bundleIdentifier.UTF8String,d.size());
                return ok?0:3;
            } catch(const std::exception &e) { fprintf(stderr,"%s\n",e.what()); return 4; }
        }
        __attribute__((objc_precise_lifetime)) IMKServer *server=[[IMKServer alloc] initWithName:name bundleIdentifier:bundle.bundleIdentifier];
        if(!server) return 5;
        try { (void)SQDictionary(); } catch(...) { return 6; }
        modeIndicator=[SQModeIndicator new];
        [modeIndicator start];
        [NSApp run];
    }
    return 0;
}
