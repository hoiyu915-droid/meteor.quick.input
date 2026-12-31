#import "Common.h"
#import "Install.h"
using namespace quick;
NSView *SQVocabularyPreview(SQModel *,BOOL);

@interface SQTrial : NSTextView
@property(nonatomic,strong) SQModel *model;
@property(nonatomic,copy) void (^onChange)(void);
- (void)performInput:(const std::string &)key;
- (void)slot:(NSInteger)slot;
- (void)showExample:(NSString *)keys;
@end

@implementation SQTrial
// This view runs its own isolated composition. In particular, the user's
// current Chinese keyboard may deliver 手 for Q instead of an ASCII letter.
// Keep the system input source untouched and translate only this view's keys.
- (NSTextInputContext *)inputContext { return nil; }
- (void)accept:(const Result &)result {
    if(!result.insert.empty()) [self insertText:SQText(result.insert) replacementRange:NSMakeRange(NSNotFound,0)];
    Session &s=*_model->state;
    if(!s.raw.empty()) {
        NSString *mark=SQText(s.marked());
        [self setMarkedText:mark selectedRange:NSMakeRange(mark.length,0) replacementRange:NSMakeRange(NSNotFound,0)];
    } else if(result.cancelled && self.hasMarkedText) {
        [self setMarkedText:@"" selectedRange:NSMakeRange(0,0) replacementRange:NSMakeRange(NSNotFound,0)];
        [self unmarkText];
    }
    if(self.onChange) self.onChange();
}
- (void)performInput:(const std::string &)key {
    auto result=[self.model input:key];
    if(!result.handled && key.size()==1) result.insert=key;
    [self accept:result];
}
- (void)slot:(NSInteger)slot {
    [self.model cancelModifierTap];
    if(slot<0) [self performInput:slot==-1?"previous":"next"];
    else {
        Result r=[self.model pick:self.model->state->page()*9+slot];
        [self accept:r];
    }
    [self.window makeFirstResponder:self];
}
- (void)showExample:(NSString *)keys {
    [self.model cancelModifierTap];
    if(self.hasMarkedText) [self performInput:"esc"];
    self.model->state->breakSequence();
    self.model->state->latin=false;
    self.model->state->raw=keys.UTF8String;
    self.model->state->refresh();
    [self accept:Result{}];
    [self.window makeFirstResponder:self];
}
- (void)flagsChanged:(NSEvent *)event {
    if([self.model observeModifierTap:event]) [self performInput:"modifierTap"];
    [super flagsChanged:event];
}
- (BOOL)resignFirstResponder {
    [self.model cancelModifierTap];
    return [super resignFirstResponder];
}
- (void)keyDown:(NSEvent *)event {
    [self.model observeModifierTap:event];
    auto key=SQKey(event);
    NSEventModifierFlags flags=event.modifierFlags;
    if(key.empty() && !(flags & (NSEventModifierFlagCommand|NSEventModifierFlagOption|NSEventModifierFlagControl))) {
        static const unsigned short positions[]={
            kVK_ANSI_A,kVK_ANSI_B,kVK_ANSI_C,kVK_ANSI_D,kVK_ANSI_E,kVK_ANSI_F,kVK_ANSI_G,
            kVK_ANSI_H,kVK_ANSI_I,kVK_ANSI_J,kVK_ANSI_K,kVK_ANSI_L,kVK_ANSI_M,kVK_ANSI_N,
            kVK_ANSI_O,kVK_ANSI_P,kVK_ANSI_Q,kVK_ANSI_R,kVK_ANSI_S,kVK_ANSI_T,kVK_ANSI_U,
            kVK_ANSI_V,kVK_ANSI_W,kVK_ANSI_X,kVK_ANSI_Y,kVK_ANSI_Z
        };
        const bool capital=bool(flags&NSEventModifierFlagShift)!=bool(flags&NSEventModifierFlagCapsLock);
        for(unsigned i=0;i<26;i++) if(event.keyCode==positions[i]) {
            key=std::string(1,char((capital?'A':'a')+i)); break;
        }
    }
    BOOL wasAssociating=self.model->state->associating();
    if(!key.empty()) {
        Result result=[self.model input:key];
        if(result.handled) { [self accept:result]; return; }
        if(wasAssociating && self.onChange) self.onChange();
        if(key.size()==1) {
            [self insertText:SQText(key) replacementRange:NSMakeRange(NSNotFound,0)]; return;
        }
    } else if(wasAssociating) { [self performInput:"esc"]; }
    if(key=="delete") { [self deleteBackward:nil]; return; }
    if(key=="return") { [self insertNewline:nil]; return; }
    if(key=="left") { [self moveLeft:nil]; return; }
    if(key=="right") { [self moveRight:nil]; return; }
    [super keyDown:event];
}
- (void)mouseDown:(NSEvent *)event {
    [self.model cancelModifierTap];
    if(self.model->state->associating()) [self performInput:"esc"];
    if(!self.model->state->raw.empty()) [self performInput:self.model->state->punctuating()?"return":"raw"];
    [super mouseDown:event];
}
- (void)paste:(id)sender {
    [self.model cancelModifierTap];
    if(self.model->state->associating()) [self performInput:"esc"];
    if(!self.model->state->raw.empty()) [self performInput:self.model->state->punctuating()?"return":"raw"];
    [super pasteAsPlainText:sender];
}
@end

@interface SQSheet : NSView
@property(nonatomic) unsigned fill;
@property(nonatomic) CGFloat radius;
@end
@implementation SQSheet
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    [SQColor(self.fill) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:_radius yRadius:_radius] fill];
}
@end

static NSTextField *label(NSView *root,NSString *str,CGFloat x,CGFloat y,CGFloat w,CGFloat h,CGFloat size,NSFontWeight weight,unsigned color) {
    NSTextField *field=[NSTextField labelWithString:str];
    field.frame=NSMakeRect(x,y,w,h); field.textColor=SQColor(color);
    field.font=[NSFont systemFontOfSize:size weight:weight]; field.lineBreakMode=NSLineBreakByTruncatingTail;
    [root addSubview:field]; return field;
}

@interface SQExampleButton : NSButton
@property(nonatomic,copy) NSString *keys,*phrase;
@property(nonatomic) BOOL current;
@end
@implementation SQExampleButton
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return NO; }
- (void)drawRect:(NSRect)r {
    BOOL sel=_current||self.highlighted;
    NSBezierPath *box=[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,.5,.5) xRadius:9 yRadius:9];
    [SQColor(sel?0xe6f0fb:0xffffff) setFill]; [box fill];
    [SQColor(sel?0x3976b3:0xd3dfeb) setStroke]; [box stroke];
    NSFont *phraseFont=[NSFont systemFontOfSize:13.5 weight:NSFontWeightMedium];
    NSFont *keyFont=[NSFont monospacedSystemFontOfSize:12.5 weight:NSFontWeightRegular]
        ?:[NSFont userFixedPitchFontOfSize:12.5];
    [_phrase drawAtPoint:NSMakePoint(9,7) withAttributes:SQAttributes(phraseFont,SQColor(0x172d46))];
    [_keys drawAtPoint:NSMakePoint(9,30) withAttributes:SQAttributes(keyFont,SQColor(sel?0x174c8e:0x506176))];
}
@end

@interface SQPreview : NSObject <NSApplicationDelegate, NSWindowDelegate>
@property(nonatomic,strong) NSWindow *window;
@property(nonatomic,strong) SQTrial *trial;
@property(nonatomic,strong) SQBar *bar;
@property(nonatomic,strong) NSTextField *caption,*status,*hint;
@property(nonatomic,strong) NSButton *installButton;
@property(nonatomic,strong) NSArray<SQExampleButton *> *examples;
@property(nonatomic,strong) SQModel *model;
@property(nonatomic,strong) NSTimer *timer;
- (void)makeWindow;
- (void)refresh;
@end

@implementation SQPreview
- (void)buildMenu {
    NSMenu *menu=[NSMenu new],*app=[NSMenu new],*edit=[[NSMenu alloc] initWithTitle:@"編輯"];
    [menu addItemWithTitle:@"速成連打" action:nil keyEquivalent:@""].submenu=app;
    [app addItemWithTitle:@"關閉速成連打試打視窗" action:@selector(terminate:) keyEquivalent:@"q"];
    [menu addItemWithTitle:@"編輯" action:nil keyEquivalent:@""].submenu=edit;
    [edit addItemWithTitle:@"還原" action:@selector(undo:) keyEquivalent:@"z"];
    [edit addItemWithTitle:@"重做" action:@selector(redo:) keyEquivalent:@"Z"];
    [edit addItem:NSMenuItem.separatorItem];
    [edit addItemWithTitle:@"剪下" action:@selector(cut:) keyEquivalent:@"x"];
    [edit addItemWithTitle:@"複製" action:@selector(copy:) keyEquivalent:@"c"];
    [edit addItemWithTitle:@"貼上" action:@selector(paste:) keyEquivalent:@"v"];
    [edit addItemWithTitle:@"全選" action:@selector(selectAll:) keyEquivalent:@"a"];
    NSApp.mainMenu=menu;
}
- (void)makeWindow {
    [self buildMenu];
    _model=[[SQModel alloc] initWithPersistence:NO];
    _window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,814,494)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|NSWindowStyleMaskFullSizeContentView
        backing:NSBackingStoreBuffered defer:NO];
    _window.title=@"速成連打"; _window.titlebarAppearsTransparent=YES; _window.titleVisibility=NSWindowTitleHidden;
    _window.releasedWhenClosed=NO; _window.delegate=self;
    SQSheet *root=[[SQSheet alloc] initWithFrame:_window.contentView.bounds]; root.fill=0xf5f7fb;
    _window.contentView=root;
    NSImageView *icon=[[NSImageView alloc] initWithFrame:NSMakeRect(22,34,62,62)];
    // A freshly mounted or unregistered copy may only have the generic
    // Launch Services icon. Use the bundled artwork for the preview itself.
    NSURL *art=[NSBundle.mainBundle URLForResource:@"Flow" withExtension:@"icns"];
    icon.image=(art?[[NSImage alloc] initWithContentsOfURL:art]:nil) ?: [NSImage imageNamed:NSImageNameApplicationIcon];
    [root addSubview:icon];
    label(root,@"速成連打",92,36,335,35,26,NSFontWeightSemibold,0x172d46);
    label(root,@"繁體中文　·　倉頡三代首尾碼",93,71,385,23,13,NSFontWeightRegular,0x536479);
    NSButton *help=[NSButton buttonWithTitle:@"使用說明" target:self action:@selector(help:)];
    help.frame=NSMakeRect(677,49,111,32); [root addSubview:help];
    label(root,@"試打區",30,111,110,24,15,NSFontWeightSemibold,0x182f49);
    _caption=label(root,@"試打不會改變系統的選字排序",120,113,540,21,13,NSFontWeightRegular,0x516175);
    NSButton *history=[NSButton buttonWithTitle:@"試打紀錄…" target:self action:@selector(history:)];
    history.frame=NSMakeRect(590,103,120,31); [root addSubview:history];
    NSButton *clear=[NSButton buttonWithTitle:@"清除" target:self action:@selector(clear:)];
    clear.frame=NSMakeRect(715,103,74,31); [root addSubview:clear];
    SQSheet *area=[[SQSheet alloc] initWithFrame:NSMakeRect(30,141,754,104)]; area.radius=11; area.fill=0xffffff;
    [root addSubview:area];
    NSScrollView *scroll=[[NSScrollView alloc] initWithFrame:NSMakeRect(9,9,736,86)];
    scroll.hasVerticalScroller=YES; scroll.autohidesScrollers=YES;
    scroll.drawsBackground=NO; scroll.borderType=NSNoBorder;
    _trial=[[SQTrial alloc] initWithFrame:NSMakeRect(0,0,scroll.contentSize.width,scroll.contentSize.height)];
    _trial.model=_model; _trial.richText=NO; _trial.font=[NSFont systemFontOfSize:25];
    _trial.textColor=SQColor(0x102a44); _trial.insertionPointColor=SQColor(0x1560ba);
    _trial.textContainerInset=NSMakeSize(6,5); _trial.verticallyResizable=YES;
    _trial.autoresizingMask=NSViewWidthSizable;
    _trial.textContainer.widthTracksTextView=YES;
    _trial.drawsBackground=NO; _trial.automaticQuoteSubstitutionEnabled=NO; _trial.automaticSpellingCorrectionEnabled=NO;
    _trial.automaticTextReplacementEnabled=NO; _trial.allowsUndo=YES;
    [_trial setAccessibilityLabel:@"速成連打試打區"];
    scroll.documentView=_trial; [area addSubview:scroll];
    _bar=[[SQBar alloc] initWithFrame:NSMakeRect(30,254,754,60)]; [root addSubview:_bar];
    __weak SQPreview *weakSelf=self;
    _trial.onChange=^{ [weakSelf refresh]; };
    _bar.onAction=^(NSInteger slot){ [weakSelf.trial slot:slot]; };
    _hint=label(root,@"",31,323,756,23,13,NSFontWeightRegular,0x47617a);
    NSArray *keys=@[@"onmk",@"ha",@"opii",@"hiao",@"yrdeqnjd",@"qnkd",@"ab",@"onmkMac"];
    NSArray *phrases=@[@"今天",@"香 → 港",@"怎麼",@"我是",@"這樣打字",@"打架／打字",@"明／日月",@"今天Mac"];
    NSMutableArray *buttons=[NSMutableArray array];
    for(NSUInteger i=0;i<keys.count;i++) {
        SQExampleButton *b=[[SQExampleButton alloc] initWithFrame:NSMakeRect(30+95*i,351,89,55)];
        b.keys=keys[i]; b.phrase=phrases[i]; b.title=@""; b.bordered=NO; b.focusRingType=NSFocusRingTypeNone;
        [b setAccessibilityLabel:[NSString stringWithFormat:@"試打 %@ %@",b.phrase,b.keys]];
        b.target=self; b.action=@selector(example:); [root addSubview:b]; [buttons addObject:b];
    }
    _examples=buttons;
    NSBox *separator=[[NSBox alloc] initWithFrame:NSMakeRect(30,423,754,1)]; separator.boxType=NSBoxSeparator;
    [root addSubview:separator];
    _status=label(root,@"",31,445,565,29,13,NSFontWeightMedium,0x375871);
    _installButton=[NSButton buttonWithTitle:@"安裝到這台 Mac" target:self action:@selector(install:)];
    _installButton.bezelStyle=NSBezelStyleRounded; _installButton.controlSize=NSControlSizeLarge;
    _installButton.frame=NSMakeRect(594,437,195,41);
    _installButton.bezelColor=NSColor.controlAccentColor; [root addSubview:_installButton];
    [self updateInstallState]; [self refresh];
    [_window center]; [_window makeFirstResponder:_trial];
}
- (void)refresh {
    [_bar displayState:_model];
    Session &s=*_model->state;
    _caption.stringValue=s.latin?@"英文直打　·　短按左 Shift、Ctrl 或 Esc 回到速成":@"短按左 Shift 或 Ctrl 切換中英文　·　關閉視窗即清除試打紀錄";
    _hint.stringValue=@"空白或 ↓ 下一頁，↑ 上一頁，1–9 選字，0 保留原文。試試漏一碼的 onm，或用 qojd 學習「挑字」。";
    if(s.punctuating()) _hint.stringValue=@"1 全形、2 半形，也可以選其他括號。直接繼續打字就會確認反白的符號。";
    if(s.raw=="m") _hint.stringValue=@"「一」是單碼字。帶 ＋ 的字詞是延伸建議，移動滑鼠到候選上可以看完整碼。";
    if(s.raw=="onm" || s.raw=="onk" || s.raw=="omk" || s.raw=="nmk")
        _hint.stringValue=@"漏了一碼也可選「今天」。上方「補碼 onmk」顯示推斷的完整速成碼。";
    if(s.raw=="qojd") _hint.stringValue=@"選「挑」，再選「字」。重複兩次，下一次打 qojd 就能優先選「挑字」。";
    if(s.raw=="yrdeqnjd") _hint.stringValue=@"按 1 先選「這樣」，再選「打字」。也可一次選取整句。";
    if(s.raw=="ab") _hint.stringValue=@"同一串 ab 可以選「明」或「日月」。打 a'b 就會指定分開取碼。";
    if(s.raw=="qnkd") _hint.stringValue=@"小圓點代表近鍵建議。「打字」的標準碼是 qnjd，J 和 K 相鄰。";
    if(s.raw=="hiao") _hint.stringValue=@"竹戈是「我」的首尾碼，日人是「是」的首尾碼。按 1 選「我是」。";
    if(s.raw=="onmkMac") _hint.stringValue=@"混打會保留英文大小寫。按 0 可完整輸入原文 onmkMac。";
    if(s.raw=="ha") _hint.stringValue=@"先選「香」，再從聯想字選「港」和「人」。不用輸入後兩個字的速成碼。";
    if(s.raw=="opii") _hint.stringValue=@"「怎」的正碼是 hp。用 opii 也可以選「怎麼」，再從聯想字選「樣」或「辦」。";
    if(s.associating()) _hint.stringValue=@"按 1–9 或點選接下一個字。直接打碼可略過聯想，按 Esc 收起後可輸入數字。";
    if(s.latin) _hint.stringValue=@"按住 Shift 配合字母可輸入大寫。想改回中文，也可以直接點下方的例子。";
    for(SQExampleButton *b in _examples) { b.current=[b.keys isEqual:SQText(s.raw)]; [b setNeedsDisplay:YES]; }
}
- (void)example:(SQExampleButton *)sender { [_trial showExample:sender.keys]; }
- (void)history:(id)sender { SQManageVocabulary(_model); }
- (void)clear:(id)sender {
    [_model cancelModifierTap];
    if(_trial.hasMarkedText) [_trial performInput:"esc"];
    _model->state->reset(); _trial.string=@""; [_window makeFirstResponder:_trial]; [self refresh];
}
- (void)help:(id)sender {
    NSString *p=[SQRootPath() stringByAppendingPathComponent:@"使用說明.html"];
    [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:p]];
}
- (void)updateInstallState {
    BOOL ready=SQReady();
    if(ready) {
        _status.stringValue=@"已加入輸入方式　·　從選單列選「速成連打」即可使用。";
        _status.textColor=SQColor(0x116c56);
        _installButton.title=@"在 Finder 顯示";
        [_timer invalidate]; _timer=nil;
    } else {
        _status.stringValue=@"離線運作，安裝只影響目前帳號，原本的輸入法會保留。";
        _installButton.title=@"安裝到這台 Mac";
    }
}
- (void)install:(id)sender {
    if(SQReady()) {
        [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:SQDestination()]]];
        return;
    }
    _installButton.enabled=NO;
    NSString *path=[NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:SQ_FILE];
    NSString *error=SQInstall(path);
    [self updateInstallState]; _installButton.enabled=YES;
    if(error && !SQReady()) {
        if([NSFileManager.defaultManager fileExistsAtPath:SQDestination()] &&
           [error containsString:@"已複製"]) {
            _status.stringValue=@"已複製。請確認 macOS 的「允許」提示，或到「鍵盤」設定加入。";
            __weak SQPreview *weakSelf=self;
            [_timer invalidate];
            _timer=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
                if(SQReady()) [weakSelf updateInstallState];
            }];
        } else {
            NSAlert *a=[NSAlert new]; a.messageText=@"未完成安裝"; a.informativeText=error;
            [a beginSheetModalForWindow:_window completionHandler:nil];
        }
    }
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    [self makeWindow]; [_window makeKeyAndOrderFront:nil]; [NSApp activateIgnoringOtherApps:YES];
}
- (void)applicationDidBecomeActive:(NSNotification *)note {
    if(_window && !_timer) [self updateInstallState];
}
- (void)applicationDidResignActive:(NSNotification *)note { [_model cancelModifierTap]; }
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender { return YES; }
@end

static void capture(NSView *v,NSString *path) {
    [v layoutSubtreeIfNeeded]; [v displayIfNeeded];
    NSBitmapImageRep *image=[v bitmapImageRepForCachingDisplayInRect:v.bounds];
    [v cacheDisplayInRect:v.bounds toBitmapImageRep:image];
    NSData *png=[image representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if(!png.length || ![png writeToFile:path atomically:YES]) {
        fprintf(stderr,"Could not render %s\n",path.fileSystemRepresentation);
        exit(31);
    }
}

int main(int argc,const char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        __attribute__((objc_precise_lifetime)) SQPreview *app=[SQPreview new];
        if(argc==3 && !strcmp(argv[1],"--render")) {
            [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited]; [NSApp finishLaunching];
            [app makeWindow];
            NSString *folder=[NSString stringWithUTF8String:argv[2]];
            NSView *content=app.window.contentView;
            [app.trial showExample:@"yrdeqnjd"];
            capture(content,[folder stringByAppendingPathComponent:@"preview.png"]);
            for(NSString *theme in @[@"light",@"dark"]) {
                app.window.appearance=[NSAppearance appearanceNamed:[theme isEqual:@"dark"]?NSAppearanceNameDarkAqua:NSAppearanceNameAqua];
                for(NSString *key in @[@"m",@"onm",@"onmk",@"hiao",@"yrdeqnjd",@"qnkd",@"ab",@"onmkMac",@"hi",@"qojd",@"Mac",@"yrdeqjd"]) {
                    [app.trial showExample:key]; app.bar.frame=NSMakeRect(30,254,app.bar.desiredWidth,app.bar.desiredHeight);
                    if(app.bar.desiredWidth!=620 || app.bar.desiredHeight!=60) return 9;
                    capture(app.bar,[folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@.png",key,theme]]);
                    if([key isEqual:@"hi"]) {
                        [app.trial performInput:"next"];
                        capture(app.bar,[folder stringByAppendingPathComponent:[NSString stringWithFormat:@"hi-page2-%@.png",theme]]);
                    }
                    if([key isEqual:@"m"]) {
                        app.model->state->extensions=false;
                        [app.trial showExample:key];
                        if(app.bar.desiredWidth!=620 || app.model->state->choices.size()!=2) return 10;
                        capture(app.bar,[folder stringByAppendingPathComponent:[NSString stringWithFormat:@"m-no-extras-%@.png",theme]]);
                        app.model->state->extensions=true;
                    }
                }
            }
            for(int pass=0;pass<2;pass++) {
                [app.trial showExample:@"yrdeqnjd"]; [app.trial slot:0];
                if(![app.trial.string hasSuffix:@"這樣qnjd"]) return 5;
                [app.trial slot:0]; if(![app.trial.string hasSuffix:@"這樣打字"]) return 6;
                if(app.model->state->phrases.size()!=size_t(pass)) return 15;
            }
            app.window.appearance=[NSAppearance appearanceNamed:NSAppearanceNameAqua];
            [app.trial performInput:","];
            if(![app.trial.string hasSuffix:@"打字，"] || !app.trial.hasMarkedText) return 16;
            capture(app.bar,[folder stringByAppendingPathComponent:@"comma.png"]);
            [app.trial performInput:"o"];
            if(![app.trial.string hasSuffix:@"打字，o"]) return 17;
            [app.trial performInput:"n"]; [app.trial performInput:"m"]; [app.trial performInput:"k"];
            [app.trial performInput:"."]; [app.trial slot:1];
            if(![app.trial.string hasSuffix:@"，今天."] || app.trial.hasMarkedText) return 18;
            [app.trial performInput:"<"];
            capture(app.bar,[folder stringByAppendingPathComponent:@"brackets.png"]);
            [app.trial slot:0]; [app.trial performInput:">"]; [app.trial slot:0];
            if(![app.trial.string hasSuffix:@"《》"] || app.bar.desiredWidth!=620) return 19;
            [app.trial showExample:@"hi"]; [app.trial slot:-2];
            if(app.model->state->page()!=1) return 7;
            [app.trial slot:-1]; if(app.model->state->page()!=0) return 8;
            for(int pass=0;pass<2;pass++) {
                [app.trial showExample:@"qojd"];
                if(app.model->state->phrases.count("qojd|挑字") ||
                   app.model->state->choices.front().text!="提案") return 20;
                for(std::string wanted:{"挑","字"}) {
                    const auto &choices=app.model->state->choices;
                    auto it=std::find_if(choices.begin(),choices.end(),[&](auto &c){return c.text==wanted;});
                    if(it==choices.end() || it-choices.begin()>=9) return 11;
                    [app.trial slot:it-choices.begin()];
                }
            }
            [app.trial showExample:@"qojd"];
            if(app.model->state->choices.front().text!="挑字") return 12;
            app.window.appearance=[NSAppearance appearanceNamed:NSAppearanceNameAqua];
            capture(app.bar,[folder stringByAppendingPathComponent:@"qojd-learned.png"]);
            capture(SQVocabularyPreview(app.model,YES),[folder stringByAppendingPathComponent:@"phrases.png"]);
            capture(SQVocabularyPreview(app.model,NO),[folder stringByAppendingPathComponent:@"ranks.png"]);
            size_t countBefore=app.model->state->counts.size();
            [app.model removeKeys:@[@"qojd|挑字"] phrases:YES];
            if(app.model->state->choices.front().text!="提案" ||
               app.model->state->phrases.count("yrdeqnjd|這樣打字")!=1 ||
               app.model->state->counts.size()!=countBefore) return 13;
            [app.model removeKeys:@[@"qo|挑"] phrases:NO];
            if(app.model->state->counts.count("qo|挑") || !app.model->state->counts.count("jd|字") ||
               app.model->state->phrases.count("yrdeqnjd|這樣打字")!=1) return 14;
            [app clear:nil];
            [app.trial showExample:@"opii"];
            if(app.model->state->choices.front().kind!=Kind::Variant) return 21;
            capture(app.bar,[folder stringByAppendingPathComponent:@"variant.png"]);
            [app.trial performInput:"1"]; [app.trial performInput:"1"];
            if(![app.trial.string isEqual:@"怎麼樣"] || app.trial.hasMarkedText) return 22;
            [app clear:nil];
            [app.trial showExample:@"ha"]; [app.trial slot:2];
            if(![app.trial.string isEqual:@"香"] || app.trial.hasMarkedText || !app.model->state->associating()) return 23;
            [app.trial slot:-2]; if(app.model->state->page()!=1) return 24;
            [app.trial slot:-1]; [app.trial slot:0];
            if(![app.trial.string isEqual:@"香港"] || app.model->state->choices.front().text!="人") return 25;
            for(NSString *theme in @[@"light",@"dark",@"classic"]) {
                app.model.classic=[theme isEqual:@"classic"];
                app.window.appearance=[NSAppearance appearanceNamed:[theme isEqual:@"dark"]?NSAppearanceNameDarkAqua:NSAppearanceNameAqua];
                [app refresh];
                if(app.bar.desiredWidth!=(app.model.classic?698:620) ||
                   ![app.bar.accessibilityLabel containsString:@"聯想"]) return 26;
                app.bar.frame=NSMakeRect(30,254,app.bar.desiredWidth,app.bar.desiredHeight);
                capture(app.bar,[folder stringByAppendingPathComponent:[NSString stringWithFormat:@"association-%@.png",theme]]);
            }
            app.model.classic=NO; app.bar.frame=NSMakeRect(30,254,754,60); [app refresh];
            capture(content,[folder stringByAppendingPathComponent:@"association-preview.png"]);
            [app.trial performInput:"1"]; [app.trial performInput:"esc"];
            if(![app.trial.string isEqual:@"香港人"] || app.trial.hasMarkedText ||
               !app.model->state->choices.empty()) return 27;
            [app clear:nil];
            [app.trial showExample:@"onhq"];
            if(app.model->state->choices.front().text!="創舉") return 28;
            [app.trial slot:3];
            if(![app.trial.string isEqual:@"今年"] || app.trial.hasMarkedText) return 29;
            [app clear:nil];
            for(char key:std::string("opii11,bfojii1,onmk11111.1"))
                [app.trial performInput:std::string(1,key)];
            if(![app.trial.string isEqual:@"怎麼樣，為什麼，今天天氣很好。"] ||
               app.trial.hasMarkedText || !app.model->state->choices.empty()) return 30;
            [app clear:nil];
            // Deliver directly to the hidden trial view. No keyboard events
            // are posted to the system or the user's foreground client.
            auto modifier=[&](UInt16 code,BOOL down) {
                const auto flag=code==kVK_Shift?NSEventModifierFlagShift:NSEventModifierFlagControl;
                [app.trial flagsChanged:[NSEvent keyEventWithType:NSEventTypeFlagsChanged
                    location:NSZeroPoint modifierFlags:down?flag:0
                    timestamp:down?1.0:1.1 windowNumber:0 context:nil characters:@""
                    charactersIgnoringModifiers:@"" isARepeat:NO keyCode:code]];
            };
            auto shift=[&](BOOL down) { modifier(kVK_Shift,down); };
            auto letter=[&](NSString *ch, UInt16 code, BOOL shifted) {
                [app.trial keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                    modifierFlags:shifted?NSEventModifierFlagShift:0 timestamp:1.05 windowNumber:0
                    context:nil characters:ch charactersIgnoringModifiers:ch.lowercaseString isARepeat:NO keyCode:code]];
            };
            [app.trial showExample:@"Hello"];
            shift(YES); shift(NO);
            if(!app.model->state->latin || ![app.trial.string isEqual:@"Hello"] || app.trial.hasMarkedText) return 32;
            letter(@",",kVK_ANSI_Comma,NO); letter(@" ",kVK_Space,NO);
            shift(YES); letter(@"M",kVK_ANSI_M,YES); shift(NO);
            letter(@"a",kVK_ANSI_A,NO); letter(@"c",kVK_ANSI_C,NO);
            shift(YES); letter(@"!",kVK_ANSI_1,YES); shift(NO);
            if(!app.model->state->latin || ![app.trial.string isEqual:@"Hello, Mac!"] ||
               !app.model->state->choices.empty() || app.trial.hasMarkedText) return 33;
            capture(content,[folder stringByAppendingPathComponent:@"english.png"]);
            shift(YES); shift(NO);
            for(char k:std::string("onmk1")) [app.trial performInput:std::string(1,k)];
            if(app.model->state->latin || ![app.trial.string isEqual:@"Hello, Mac!今天"] ||
               app.trial.hasMarkedText) return 34;
            [app clear:nil];
            [app.trial showExample:@"iPhone"];
            modifier(kVK_Control,YES); modifier(kVK_Control,NO);
            if(!app.model->state->latin || ![app.trial.string isEqual:@"iPhone"] || app.trial.hasMarkedText) return 35;
            letter(@"X",kVK_ANSI_X,YES);
            modifier(kVK_RightControl,YES); modifier(kVK_RightControl,NO);
            for(char k:std::string("yrao1")) [app.trial performInput:std::string(1,k)];
            if(app.model->state->latin || ![app.trial.string isEqual:@"iPhoneX這是"] ||
               app.trial.hasMarkedText) return 36;
            printf("PASS AppKit layout, punctuation, prefix/suffix, paging, repeat learning, removal, root aliases, continuous associations, left Shift and both Controls\n"); return 0;
        }
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        NSApp.delegate=app; [NSApp run];
    }
    return 0;
}
