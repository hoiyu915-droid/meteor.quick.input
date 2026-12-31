// Dedicated, plain AppKit client. No Quick engine is linked into this host.
// Check only this temporary document. Never post keyboard events to the
// system, listen to other applications or store user input.
#import "../Mac/Install.h"
#import "../Mac/Common.h"
#import <IOKit/hidsystem/IOLLEvent.h>

@interface StopTest : NSObject
@property(nonatomic) BOOL done;
@end
@implementation StopTest
- (void)stopTest:(id)sender { self.done=YES; }
@end

// Exercise the installed IME through this view's own text input context.
// Quartz-backed events take the same AppKit conversion path as real keys.
static bool testModifiers(NSTextView *text,StopTest *stop) {
    NSTextInputContext *context=text.inputContext;
    auto send=[&](CGKeyCode code, CGEventFlags flags=0, bool modifier=false, double pause=.015) {
        if(stop.done || !text.window.isKeyWindow || text.window.firstResponder!=text ||
           ![context.selectedKeyboardInputSource hasPrefix:SQ_BUNDLE]) return false;
        CGEventRef event=CGEventCreateKeyboardEvent(NULL,code,!modifier || flags!=0);
        if(!event) return false;
        if(modifier) CGEventSetType(event,kCGEventFlagsChanged);
        CGEventSetFlags(event,flags);
        NSEvent *key=[NSEvent eventWithCGEvent:event];
        CFRelease(event);
        if(!key) return false;
        [context handleEvent:key];
        SQPump(pause);
        return true;
    };
    const CGEventFlags ctrl=kCGEventFlagMaskControl|NX_DEVICELCTLKEYMASK;
    const CGEventFlags right=kCGEventFlagMaskControl|NX_DEVICERCTLKEYMASK;
    const CGEventFlags shift=kCGEventFlagMaskShift|NX_DEVICELSHIFTKEYMASK;
    auto tap=[&](CGKeyCode code,CGEventFlags flags,double hold=.06) {
        return send(code,flags,true,hold) && send(code,0,true,.05);
    };
    auto type=[&](std::initializer_list<CGKeyCode> codes) {
        for(auto code:codes) if(!send(code)) return false;
        return true;
    };
    auto check=[&](NSString *expected,BOOL marked,const char *step) {
        const bool ok=[text.string isEqual:expected] && text.hasMarkedText==marked;
        printf("%s %s\n",ok?"PASS":"FAIL",step);
        return ok;
    };
    return type({kVK_ANSI_H,kVK_ANSI_E,kVK_ANSI_L}) && check(@"hel",YES,"composition") &&
        tap(kVK_Control,ctrl) && check(@"hel",NO,"left Ctrl preserves raw letters") &&
        type({kVK_ANSI_L,kVK_ANSI_O,kVK_ANSI_Comma,kVK_Space}) && check(@"hello, ",NO,"English passthrough") &&
        tap(kVK_RightControl,right) && type({kVK_ANSI_O,kVK_ANSI_N,kVK_ANSI_M,kVK_ANSI_K,kVK_ANSI_1}) &&
        check(@"hello, 今天",NO,"right Ctrl returns to Chinese") &&
        tap(kVK_Control,ctrl,.36) && type({kVK_ANSI_Y,kVK_ANSI_R,kVK_ANSI_D,kVK_ANSI_E,kVK_ANSI_1}) &&
        check(@"hello, 今天這樣",NO,"long Ctrl") &&
        send(kVK_Control,ctrl,true) && send(kVK_ANSI_C,ctrl) && send(kVK_Control,0,true) &&
        type({kVK_ANSI_Q,kVK_ANSI_N,kVK_ANSI_J,kVK_ANSI_D,kVK_ANSI_1}) && check(@"hello, 今天這樣打字",NO,"Ctrl+C") &&
        tap(kVK_Shift,shift) && type({kVK_Space,kVK_ANSI_1,kVK_ANSI_2,kVK_ANSI_3}) &&
        check(@"hello, 今天這樣打字 123",NO,"left Shift to English") &&
        tap(kVK_Shift,shift) && type({kVK_ANSI_Period,kVK_ANSI_1}) &&
        check(@"hello, 今天這樣打字 123。",NO,"left Shift to Chinese");
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        NSDictionary *targets=@{@"--interactive":@"今天Mac這樣打字", @"--phrases":@"挑字挑字挑字",
            @"--punctuation":@"今天，我是,《日月》", @"--quotes":@"「日月」『今天』",
            @"--associations":@"香港人，怎麼樣，今天天氣很好。", @"--shift":@"這是Hello, Mac! 123今天",
            @"--modifiers":@"hello, 今天這樣打字 123。"};
        NSString *expected=argc==2?targets[[NSString stringWithUTF8String:argv[1]]]:nil;
        if(!expected) {
            fprintf(stderr,"Usage: Scripts/live-test.sh --interactive | --phrases | --punctuation | --quotes | --associations | --shift | --modifiers\n");
            return 2;
        }
        const bool automatic=!strcmp(argv[1],"--modifiers");
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        NSString *saved=SQCurrentID();
        NSRunningApplication *original=NSWorkspace.sharedWorkspace.frontmostApplication;
        if(!saved.length || !SQReady()) { SQReport(); return 8; }
        NSWindow *w=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,720,164)
            styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        w.title=@"速成連打 · 系統試打";
        NSTextView *text=[[NSTextView alloc] initWithFrame:NSMakeRect(0,48,720,116)];
        text.richText=NO; text.font=[NSFont systemFontOfSize:25];
        text.textContainerInset=NSMakeSize(20,24); text.automaticQuoteSubstitutionEnabled=NO;
        text.automaticSpellingCorrectionEnabled=NO;
        [w.contentView addSubview:text];
        StopTest *stop=[StopTest new];
        NSButton *button=[NSButton buttonWithTitle:@"結束測試，還原輸入法" target:stop action:@selector(stopTest:)];
        button.frame=NSMakeRect(515,8,195,32);
        [w.contentView addSubview:button];
        NSTextField *hint=[NSTextField labelWithString:automatic?@"正在驗證左 Shift 和左右 Ctrl，無須輸入。":[NSString stringWithFormat:@"試打目標　%@　·　兩分鐘後自動結束",expected]];
        hint.frame=NSMakeRect(18,12,490,20);
        hint.textColor=NSColor.secondaryLabelColor;
        [w.contentView addSubview:hint];
        [w center]; [w makeKeyAndOrderFront:nil]; [NSApp activateIgnoringOtherApps:YES];
        [w makeFirstResponder:text]; SQPump(.2);
        int failures=0;
        @try {
            if(!SQSelect(SQ_MODE)) { SQReport(); failures=1; }
            else {
                SQPump(.65); SQReport();
                printf("Host=%s context=%s\n",NSBundle.mainBundle.bundleIdentifier.UTF8String,text.inputContext.selectedKeyboardInputSource.UTF8String);
                fflush(stdout);
                if(automatic && !testModifiers(text,stop)) failures++;
                NSTimeInterval end=NSProcessInfo.processInfo.systemUptime+120;
                while(!automatic && !stop.done && NSProcessInfo.processInfo.systemUptime<end) {
                    SQPump(.08);
                    if([text.string isEqual:expected] && !text.hasMarkedText) break;
                }
                BOOL ok=[text.string isEqual:expected] && !text.hasMarkedText;
                printf("%s standard NSTextView expected %s, marked=%d\n",ok?"PASS":"FAIL",expected.UTF8String,text.hasMarkedText);
                if(!ok) failures++;
            }
        } @catch(NSException *exception) {
            fprintf(stderr,"EXCEPTION %s\n",exception.name.UTF8String); failures++;
        } @finally {
            if(text.hasMarkedText) [text.inputContext discardMarkedText];
            BOOL restored=SQSelect(saved);
            [w orderOut:nil];
            if([NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier isEqual:NSBundle.mainBundle.bundleIdentifier])
                [original activateWithOptions:0];
            SQPump(.12);
            printf("restore=%d, current=%s\n",restored,SQCurrentID().UTF8String);
            if(!restored || ![SQCurrentID() isEqual:saved]) failures++;
        }
        printf("%s system input check, %d failures\n",failures?"FAIL":"PASS",failures);
        return failures?1:0;
    }
}
