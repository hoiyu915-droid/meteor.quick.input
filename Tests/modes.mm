// Exercise the actual controller with an unattached text view. No keys are
// posted, no menu is opened, and no system input source is selected.
#define main FlowQuickServerMain
#import "../Mac/InputMethod.mm"
#undef main

@interface ModeDisplay : SQModeIndicator
@property(nonatomic) BOOL selected;
@property(nonatomic,copy) NSString *glyph;
@end
@implementation ModeDisplay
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
bool testInputModes() {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
    ModeClient *view=[[ModeClient alloc] initWithFrame:NSMakeRect(0,0,500,60)];
    view.richText=NO;
    ModeController *controller=[[ModeController alloc] init];
    controller.view=view;
    SQModel *model=[[SQModel alloc] initWithPersistence:NO];
    [controller setValue:model forKey:@"model"];
    auto send=[&](NSString *s,unsigned short code, double time=0.) {
        NSEvent *ev=[NSEvent keyEventWithType:s?NSEventTypeKeyDown:NSEventTypeFlagsChanged
            location:NSZeroPoint modifierFlags:time==1?NSEventModifierFlagShift:0 timestamp:time
            windowNumber:0 context:nil characters:s?:@"" charactersIgnoringModifiers:s?:@""
            isARepeat:NO keyCode:code];
        return [controller handleEvent:ev client:view];
    };
    auto tap=[&] { return !send(nil,kVK_Shift,1) && !send(nil,kVK_Shift,1.1); };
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
    VERIFY([view.string isEqual:@"這是Hello今天"] && !view.hasMarkedText && !view.window);
    SQModel *next=[[SQModel alloc] initWithPersistence:NO];
    next->state->latin=true;
    [display activate:next];
    [controller deactivateServer:view];
    VERIFY([display.glyph isEqual:@"英"] && display.owner==next);
    [display deactivate:next];
    VERIFY([display.glyph isEqual:@"中"]);
    modeIndicator=nil;
    return true;
}
