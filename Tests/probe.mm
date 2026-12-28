// Dedicated, plain AppKit client. No Quick engine is linked into this host.
// Only check the final contents of this temporary test document. No listening
// to other applications, synthetic keystrokes or storage of user input.
#import "../Mac/Install.h"
#import "../Mac/Common.h"
@interface StopTest : NSObject
@property(nonatomic) BOOL done;
@end
@implementation StopTest
- (void)stopTest:(id)sender { self.done=YES; }
@end
int main(int argc, const char **argv) {
    @autoreleasepool {
        NSDictionary *targets=@{@"--interactive":@"今天Mac這樣打字", @"--phrases":@"挑字挑字挑字",
            @"--punctuation":@"今天，我是,《日月》", @"--quotes":@"「日月」『今天』",
            @"--associations":@"香港人，怎麼樣，今天天氣很好。", @"--shift":@"這是Hello, Mac! 123今天"};
        NSString *expected=argc==2?targets[[NSString stringWithUTF8String:argv[1]]]:nil;
        if(!expected) {
            fprintf(stderr,"Usage: Scripts/live-test.sh --interactive | --phrases | --punctuation | --quotes | --associations | --shift\n");
            return 2;
        }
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
        NSTextField *hint=[NSTextField labelWithString:[NSString stringWithFormat:@"試打目標　%@　·　兩分鐘後自動結束",expected]];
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
                NSTimeInterval end=NSProcessInfo.processInfo.systemUptime+120;
                while(!stop.done && NSProcessInfo.processInfo.systemUptime<end) {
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
