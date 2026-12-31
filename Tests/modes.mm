// Exercise the actual controller with an unattached text view. No keys are
// posted, no menu is opened, and no system input source is selected.
#define main FlowQuickServerMain
#import "../Mac/InputMethod.mm"
#undef main

@interface ModeDisplay : SQModeIndicator
@property(nonatomic) BOOL selected;
@property(nonatomic) BOOL systemMenuHidden;
@property(nonatomic) NSInteger selections;
@property(nonatomic,copy) NSString *glyph;
@end
@implementation ModeDisplay
- (NSArray<NSDictionary *> *)availableSources {
    return @[@{@"id":@"com.apple.keylayout.ABC",@"name":@"ABC",@"ours":@NO},
             @{@"id":@"test.quick",@"name":@"速成連打",@"ours":@YES}];
}
- (NSDictionary *)currentSource { return self.availableSources[self.selected?1:0]; }
- (BOOL)selectSourceID:(NSString *)identifier {
    self.selections++;
    self.selected=[identifier isEqual:@"test.quick"];
    return YES;
}
- (void)display:(NSString *)glyph { self.glyph=glyph; }
@end

@interface ModeClient : NSTextView
@end
@implementation ModeClient
- (void)overrideKeyboardWithKeyboardNamed:(NSString *)name {}
- (void)setMarkedText:(id)string selectionRange:(NSRange)sel replacementRange:(NSRange)rep {
    [self setMarkedText:string selectedRange:sel replacementRange:rep];
}
@end

@interface ModeController : SQInputController
@property(nonatomic,strong) ModeClient *view;
@end
@implementation ModeController
- (id<IMKTextInput,NSObject>)client { return (id)self.view; }
- (void)showForClient:(id<IMKTextInput>)client {}
- (void)showModeForClient:(id<IMKTextInput>)client {}
@end

#define VERIFY(x) do { if(!(x)){fprintf(stderr,"FAIL modes %d %s\n",__LINE__,#x); return false;} } while(false)
static id testSourceValue(id record,CFStringRef key) {
    return record[(__bridge NSString *)key];
}
bool testInputModes() {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
    auto source=^(NSString *bundle,CFStringRef type,BOOL canSelect) {
        return @{(__bridge NSString *)kTISPropertyBundleID:bundle,
                 (__bridge NSString *)kTISPropertyInputSourceType:(__bridge NSString *)type,
                 (__bridge NSString *)kTISPropertyInputSourceIsSelectCapable:@(canSelect)};
    };
    id abc=source(@"test.abc",kTISTypeKeyboardLayout,YES);
    id quick=source(@"test.quick",kTISTypeKeyboardInputMode,YES);
    id parent=source(@"test.quick",kTISTypeKeyboardInputMethodModeEnabled,NO);
    id cached=source(@"test.removed",kTISTypeKeyboardInputMode,YES);
    id single=source(@"test.single",kTISTypeKeyboardInputMethodWithoutModes,YES);
    NSArray *onlyActive=SQSelectableKeyboards(@[abc,cached,quick,single,parent],testSourceValue);
    VERIFY(([onlyActive isEqual:@[abc,quick,single]]));
    ModeClient *view=[[ModeClient alloc] initWithFrame:NSMakeRect(0,0,500,60)];
    view.richText=NO;
    ModeController *controller=[[ModeController alloc] init];
    controller.view=view;
    SQModel *model=[[SQModel alloc] initWithPersistence:NO];
    [controller setValue:model forKey:@"model"];
    auto send=[&](NSString *s,unsigned short code, double time=0., NSEventModifierFlags flags=0) {
        NSEvent *ev=[NSEvent keyEventWithType:s?NSEventTypeKeyDown:NSEventTypeFlagsChanged
            location:NSZeroPoint modifierFlags:flags timestamp:time
            windowNumber:0 context:nil characters:s?:@"" charactersIgnoringModifiers:s?:@""
            isARepeat:NO keyCode:code];
        return [controller handleEvent:ev client:view];
    };
    auto tap=[&](UInt16 code=kVK_Shift) {
        return !send(nil,code,1,code==kVK_Shift?NSEventModifierFlagShift:NSEventModifierFlagControl) &&
            !send(nil,code,1.1);
    };
    auto type=[&](const std::string &keys) {
        for(char k:keys) if(!send([NSString stringWithFormat:@"%c",k],kVK_ANSI_A)) return false;
        return true;
    };
    ModeDisplay *display=[ModeDisplay new];
    modeIndicator=display;
    display.selected=YES;
    VERIFY(display.enabled);
    [controller activateServer:view];
    VERIFY([display.glyph isEqual:@"中"]);
    VERIFY(type("yrao1") && [view.string isEqual:@"這是"] && !view.hasMarkedText);
    VERIFY(tap() && [display.glyph isEqual:@"英"] && !type("a") && !model->state->associating());
    VERIFY(send(@"\033",kVK_Escape) && [display.glyph isEqual:@"中"]);
    VERIFY(type("yrao") && view.hasMarkedText && !model->state->choices.empty());
    VERIFY(model->state->choices.front().text=="這是" && send(@"\033",kVK_Escape));
    VERIFY(!view.hasMarkedText && [view.string isEqual:@"這是"] && [display.glyph isEqual:@"中"]);
    VERIFY(type("Hello") && view.hasMarkedText && tap() && !view.hasMarkedText);
    VERIFY([view.string isEqual:@"這是Hello"] && [display.glyph isEqual:@"英"]);
    VERIFY(tap() && [display.glyph isEqual:@"中"]);
    for(UInt16 code:{kVK_Control,kVK_RightControl}) {
        VERIFY(!send(nil,code,1,NSEventModifierFlagControl) && [display.glyph isEqual:@"中"]);
        VERIFY(!send(@"\003",kVK_ANSI_C,1.04,NSEventModifierFlagControl));
        VERIFY(!send(nil,code,1.1) && [display.glyph isEqual:@"中"] && !model->state->latin);
        VERIFY(!send(nil,code,1,NSEventModifierFlagControl));
        [controller deactivateServer:view];
        [controller activateServer:view];
        VERIFY(!send(nil,code,1.1) && !model->state->latin);
    }
    VERIFY(type("Mac") && view.hasMarkedText && tap(kVK_Control) && !view.hasMarkedText);
    VERIFY([view.string isEqual:@"這是HelloMac"] && [display.glyph isEqual:@"英"] && !type("x"));
    VERIFY(tap(kVK_RightControl) && [display.glyph isEqual:@"中"]);
    VERIFY(send(@"`",kVK_ANSI_Grave) && [display.glyph isEqual:@"英"]);
    [controller changeLatin:nil];
    VERIFY([display.glyph isEqual:@"中"]);
    [controller changeIndicator:nil];
    VERIFY(!display.enabled && !display.glyph && tap() && !display.glyph);
    [controller changeIndicator:nil];
    VERIFY(display.enabled && [display.glyph isEqual:@"英"]);
    display.selected=NO;
    [display refresh];
    VERIFY(!display.glyph);
    [controller deactivateServer:view];
    display.selected=YES;
    [controller activateServer:view];
    VERIFY([display.glyph isEqual:@"中"] && type("onmk1"));
    VERIFY([view.string isEqual:@"這是HelloMac今天"] && !view.hasMarkedText && !view.window);
    ModeController *next=[ModeController new];
    SQModel *nextModel=[[SQModel alloc] initWithPersistence:NO];
    [next setValue:nextModel forKey:@"model"];
    nextModel->state->latin=true;
    [display activate:next];
    [controller deactivateServer:view];
    VERIFY([display.glyph isEqual:@"英"] && display.controller==next);
    [display deactivate:next];
    VERIFY([display.glyph isEqual:@"中"]);
    NSMenu *menu=[[NSMenu alloc] initWithTitle:@"試用"];
    display.systemMenuHidden=YES;
    [controller activateServer:view];
    [display menuNeedsUpdate:menu];
    VERIFY([menu itemWithTitle:@"速成連打"].state==NSControlStateValueOn);
    VERIFY([menu itemWithTitle:@"ABC"].state==NSControlStateValueOff);
    VERIFY([menu itemWithTitle:@"管理個人詞組與排序…"].target==display);
    VERIFY([menu itemWithTitle:@"鍵盤設定…"].target==display);
    auto click=^(NSMenu *m,NSString *title) {
        NSMenuItem *i=[m itemWithTitle:title];
        return i.target==display && i.action && [NSApp sendAction:i.action to:i.target from:i];
    };
    VERIFY(click(menu,@"速成連打") && display.selections==0);
    VERIFY(click(menu,@"英文直打　`") && model->state->latin && [display.glyph isEqual:@"英"]);
    [display menuNeedsUpdate:menu];
    VERIFY([menu itemWithTitle:@"英文直打　`"].state==NSControlStateValueOn);
    NSMenu *options=[menu itemWithTitle:@"速成連打設定"].submenu;
    VERIFY(options && ![options itemWithTitle:@"在選單列顯示中／英"]);
    VERIFY(click(options,@"左 Shift 切換中英文") && !model.leftShiftEnabled);
    NSMenuItem *native=[[controller menu] itemWithTitle:@"左 Shift 切換中英文"];
    VERIFY(native && native.state==NSControlStateValueOff);
    [controller changeOption:@{kIMKCommandMenuItemName:native}];
    VERIFY(model.leftShiftEnabled && model.controlEnabled);
    VERIFY(click(options,@"Ctrl 切換中英文") && !model.controlEnabled && model.leftShiftEnabled);
    VERIFY(tap(kVK_Control) && model->state->latin);
    VERIFY(tap(kVK_RightControl) && model->state->latin);
    VERIFY(tap() && !model->state->latin);
    native=[[controller menu] itemWithTitle:@"Ctrl 切換中英文"];
    VERIFY(native && native.state==NSControlStateValueOff);
    [controller changeOption:@{kIMKCommandMenuItemName:native}];
    VERIFY(model.controlEnabled && tap(kVK_RightControl) && model->state->latin);
    for(NSMenuItem *item in options.itemArray) {
        if(item.isSeparatorItem) continue;
        NSMenuItem *original=[[controller menu] itemWithTitle:item.title];
        VERIFY(original && original.tag==item.tag && original.state==item.state);
        VERIFY(click(options,item.title));
        VERIFY([[controller menu] itemWithTitle:item.title].state!=original.state);
        VERIFY(click(options,item.title));
        VERIFY([[controller menu] itemWithTitle:item.title].state==original.state);
    }
    VERIFY(click(menu,@"ABC") && display.selections==1 && [display.glyph isEqual:@"A"]);
    // A delayed user action on the old menu must not touch the previous client.
    VERIFY(click(menu,@"英文直打　`") && model->state->latin);
    [controller deactivateServer:view];
    [display menuNeedsUpdate:menu];
    VERIFY([display.glyph isEqual:@"A"] && [display.label containsString:@"ABC"]);
    VERIFY([menu itemWithTitle:@"ABC"].state==NSControlStateValueOn);
    VERIFY(![menu itemWithTitle:@"英文直打　`"]);
    options=[menu itemWithTitle:@"速成連打設定"].submenu;
    VERIFY(click(options,@"Ctrl 切換中英文") && !display.settingsModel.controlEnabled && model.controlEnabled);
    VERIFY(click(options,@"Ctrl 切換中英文") && display.settingsModel.controlEnabled);
    BOOL previous=display.settingsModel.classic;
    VERIFY(click(options,@"經典灰框候選窗"));
    VERIFY(display.settingsModel.classic!=previous && !model.classic);
    VERIFY(click(options,@"經典灰框候選窗") && display.settingsModel.classic==previous);
    VERIFY(click(menu,@"速成連打") && display.selections==2 && [display.glyph isEqual:@"中"]);
    [controller activateServer:view];
    [display menuNeedsUpdate:menu];
    [display activate:next];
    VERIFY(click(menu,@"英文直打　`") && nextModel->state->latin && !model->state->latin);
    [display activate:controller];
    VERIFY(tap() && [display.glyph isEqual:@"英"] && tap() && [display.glyph isEqual:@"中"]);
    display.selected=NO;
    display.systemMenuHidden=NO;
    [display refresh];
    VERIFY(!display.glyph);
    display.systemMenuHidden=YES;
    [display refresh];
    VERIFY([display.glyph isEqual:@"A"]);
    VERIFY([SQOtherGlyph(@{@"name":@"倉頡"}) isEqual:@"倉"]);
    VERIFY([SQOtherGlyph(@{@"name":@"中文"}) isEqual:@"⌨"]);
    modeIndicator=nil;
    return true;
}
