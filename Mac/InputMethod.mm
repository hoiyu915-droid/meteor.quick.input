#import <InputMethodKit/InputMethodKit.h>
#import "Common.h"
#include <exception>

using namespace quick;
static const NSRange currentSelection={NSNotFound,NSNotFound};

// The input menu is owned by macOS. A single app-owned item reflects the
// active controller's actual mode, including apps that cache the source icon.
// Never inspect a client's document or install a keyboard event monitor.
@interface SQModeIndicator : NSObject
@property(nonatomic,weak) SQModel *owner;
@property(nonatomic,strong) NSStatusItem *item;
- (void)start;
- (void)activate:(SQModel *)model;
- (void)deactivate:(SQModel *)model;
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
- (BOOL)selected {
    TISInputSourceRef src=TISCopyCurrentKeyboardInputSource();
    if(!src) return NO;
    NSString *bundle=(__bridge NSString *)TISGetInputSourceProperty(src,kTISPropertyBundleID);
    BOOL ours=[bundle isEqual:SQ_BUNDLE];
    CFRelease(src);
    return ours;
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
        _item.button.font=[NSFont systemFontOfSize:14 weight:NSFontWeightSemibold];
    }
    NSStatusBarButton *button=_item.button;
    NSString *name=[glyph isEqual:@"英"]?@"速成連打 · 英文直打":@"速成連打 · 中文模式";
    button.title=glyph;
    button.toolTip=name;
    [button setAccessibilityLabel:name];
    if(!_item.visible) _item.visible=YES;
}
- (void)refresh {
    SQModel *model=self.owner;
    NSString *glyph=model && model->state->latin?@"英":@"中";
    [self display:self.enabled && self.selected?glyph:nil];
}
- (void)activate:(SQModel *)model {
    self.owner=model;
    [self refresh];
}
- (void)deactivate:(SQModel *)model {
    // A late callback from the previous document must not change a new one.
    if(self.owner!=model) return;
    self.owner=nil;
    [self refresh];
}
- (void)sourceChanged:(NSNotification *)note {
    [self refresh];
}
- (void)start {
    [NSDistributedNotificationCenter.defaultCenter addObserver:self selector:@selector(sourceChanged:)
        name:(__bridge NSString *)kTISNotifySelectedKeyboardInputSourceChanged object:nil
        suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
    [self refresh];
}
@end

@interface SQFloating : NSPanel
@end
@implementation SQFloating
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

@interface SQInputController : IMKInputController
@end

@implementation SQInputController {
    SQModel *_model;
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
    [modeIndicator activate:_model];
    [(id<IMKTextInput>)client overrideKeyboardWithKeyboardNamed:@"com.apple.keylayout.US"];
}
- (void)deactivateServer:(id)client {
    [self commitComposition:client];
    [self hidePalettes];
    _model->state->latin=false;
    [modeIndicator deactivate:_model];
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
    [modeIndicator deactivate:_model];
    [_model cancelShiftTap];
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
    [_model cancelShiftTap];
    [self checkAssociationCaret:self.client];
    if(!_model->state->raw.empty() || _model->state->associating()) {
        Result r=slot<0 ? [_model input:slot==-1?"previous":"next"] :
            [_model pick:_model->state->page()*9+slot];
        [self apply:r to:self.client];
    }
}
- (BOOL)handleEvent:(NSEvent *)event client:(id)sender {
    if(_changing || !_model || !event || !sender) return NO;
    const BOOL tapped=[_model observeShift:event];
    if(event.type==NSEventTypeFlagsChanged) {
        if(tapped) {
            [self apply:[_model input:"shiftTap"] to:sender];
            [modeIndicator activate:_model];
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
    if(wasEnglish!=_model->state->latin) [modeIndicator activate:_model];
    return YES;
}
- (id)composedString:(id)sender { return SQText(_model->state->marked()); }
- (NSAttributedString *)originalString:(id)sender {
    return [[NSAttributedString alloc] initWithString:SQText(_model->state->raw)];
}
- (void)commitComposition:(id)sender {
    if(_changing || !_model) return;
    [_model cancelShiftTap];
    if(!_model->state->raw.empty()) {
        auto r=_model->state->finish();
        [self apply:r to:sender?:self.client];
    } else _model->state->reset();
    [self hidePalettes];
}
- (void)cancelComposition {
    [_model cancelShiftTap];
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
    option(@"左 Shift 切換中英文",@selector(changeLeftShift:),_model.leftShiftEnabled);
    option(@"在選單列顯示中／英",@selector(changeIndicator:),modeIndicator.enabled);
    option(@"中英混打",@selector(changeMixed:),_model->state->mixed);
    option(@"近鍵建議",@selector(changeCorrection:),_model->state->correction);
    option(@"易混字根",@selector(changeVariants:),_model->state->variants);
    option(@"漏碼辨認",@selector(changeMissing:),_model->state->missing);
    option(@"延伸字詞",@selector(changeExtensions:),_model->state->extensions);
    option(@"聯想字",@selector(changeAssociations:),_model->state->associations);
    [m addItem:NSMenuItem.separatorItem];
    option(@"常用字詞置前",@selector(changeLearning:),_model->state->learning);
    option(@"學習個人詞組",@selector(changePhrases:),_model->state->learnPhrases);
    [m addItemWithTitle:@"管理個人詞組與排序…" action:@selector(showVocabulary:) keyEquivalent:@""];
    [m addItem:NSMenuItem.separatorItem];
    option(@"空白選首項（關閉時翻頁）",@selector(changeSpace:),_model->state->spaceSelectsFirst);
    option(@"經典灰框候選窗",@selector(changeStyle:),_model.classic);
    [m addItem:NSMenuItem.separatorItem];
    [m addItemWithTitle:@"速成連打使用說明" action:@selector(showHelp:) keyEquivalent:@""];
    return m;
}
- (void)updateOptions {
    [_model cancelShiftTap];
    [_model saveSettings]; _model->state->refresh();
    if(!_model->state->raw.empty() || _model->state->associating()) [self showForClient:self.client];
    else [self hidePalettes];
}
- (void)changeLatin:(id)sender {
    [_model cancelShiftTap];
    auto r=[_model input:"`"];
    [self apply:r to:self.client];
    [modeIndicator activate:_model];
}
- (void)changeIndicator:(id)sender { modeIndicator.enabled=!modeIndicator.enabled; }
- (void)changeLeftShift:(id)sender { _model.leftShiftEnabled=!_model.leftShiftEnabled; [self updateOptions]; }
- (void)changeMixed:(id)sender { _model->state->mixed=!_model->state->mixed; [self updateOptions]; }
- (void)changeCorrection:(id)sender { _model->state->correction=!_model->state->correction; [self updateOptions]; }
- (void)changeMissing:(id)sender { _model->state->missing=!_model->state->missing; [self updateOptions]; }
- (void)changeExtensions:(id)sender { _model->state->extensions=!_model->state->extensions; [self updateOptions]; }
- (void)changeVariants:(id)sender { _model->state->variants=!_model->state->variants; [self updateOptions]; }
- (void)changeAssociations:(id)sender { _model->state->associations=!_model->state->associations; [self updateOptions]; }
- (void)changePhrases:(id)sender {
    _model->state->clearTrials();
    _model->state->learnPhrases=!_model->state->learnPhrases;
    [self updateOptions];
}
- (void)changeStyle:(id)sender { _model.classic=!_model.classic; [self updateOptions]; }
- (void)changeSpace:(id)sender { _model->state->spaceSelectsFirst=!_model->state->spaceSelectsFirst; [self updateOptions]; }
- (void)changeLearning:(id)sender { _model->state->learning=!_model->state->learning; [self updateOptions]; }
- (void)showVocabulary:(id)sender {
    SQModel *model=_model;
    dispatch_async(dispatch_get_main_queue(),^{ SQManageVocabulary(model); });
}
- (void)showHelp:(id)sender {
    NSURL *help=[NSBundle.mainBundle URLForResource:@"使用說明" withExtension:@"html"];
    if(help) [NSWorkspace.sharedWorkspace openURL:help];
}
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
