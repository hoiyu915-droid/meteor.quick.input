#import "../Mac/Common.h"
// Use a fresh, randomly named test application with its own preferences domain.
// The real input method's store is never read or changed by this program.
using namespace quick;
#define CHECK(x) do { if(!(x)){fprintf(stderr,"FAIL line %d %s\n",__LINE__,#x); return 1;} } while(false)
static void type(SQModel *m,const std::string &keys) {
    for(char c:keys) [m input:std::string(1,c)];
}
static void choose(SQModel *m,const std::string &word) {
    auto &choices=m->state->choices;
    auto it=std::find_if(choices.begin(),choices.end(),[&](auto &c){return c.text==word;});
    if(it!=choices.end()) [m pick:it-choices.begin()];
}
// Exercise the same US layout that the IMK controller uses. These are local
// objects for SQKey; no events are posted and the active layout never changes.
static bool testPunctuationKeys() {
    NSDictionary *query=@{(__bridge NSString *)kTISPropertyInputSourceID:@"com.apple.keylayout.US"};
    NSArray *matches=CFBridgingRelease(TISCreateInputSourceList((__bridge CFDictionaryRef)query,true));
    if(!matches.count) return false;
    auto data=(CFDataRef)TISGetInputSourceProperty((__bridge TISInputSourceRef)matches[0],kTISPropertyUnicodeKeyLayoutData);
    if(!data) return false;
    const auto *layout=reinterpret_cast<const UCKeyboardLayout *>(CFDataGetBytePtr(data));
    auto key=[&](UInt16 code,bool shifted) -> std::string {
        UInt32 dead=0;
        UniChar character[4];
        UniCharCount length=0;
        if(UCKeyTranslate(layout,code,kUCKeyActionDown,shifted?(shiftKey>>8):0,LMGetKbdType(),
                          kUCKeyTranslateNoDeadKeysMask,&dead,4,&length,character)!=noErr || length!=1)
            return {};
        NSString *text=[NSString stringWithCharacters:character length:length];
        NSEvent *event=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
            modifierFlags:shifted?NSEventModifierFlagShift:0 timestamp:0 windowNumber:0 context:nil
            characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:code];
        return SQKey(event);
    };
    SQModel *test=[[SQModel alloc] initWithPersistence:NO];
    auto &s=*test->state;
    const bool jis=KBGetLayoutType(LMGetKbdType())==kKeyboardJIS;
    const auto apostrophe=jis?key(kVK_ANSI_7,true):key(kVK_ANSI_Quote,false);
    const auto quote=jis?key(kVK_ANSI_2,true):key(kVK_ANSI_Quote,true);
    if(apostrophe!="'" || quote!="\"" || key(kVK_ANSI_Comma,false)!="," ||
       key(kVK_ANSI_Comma,true)!="<" || key(kVK_ANSI_Period,true)!=">") return false;
    s.key("a"); s.key(apostrophe); s.key("b");
    if(s.key("1").insert!="日月") return false;
    s.key(apostrophe);
    if(s.key("1").insert!="「") return false;
    type(test,"onmk");
    if(s.key("1").insert!="今天") return false;
    s.key(apostrophe);
    if(s.key("1").insert!="」") return false;
    s.key(quote);
    return s.key("1").insert=="『" && s.key(quote).handled && s.key("1").insert=="』";
}
int main(int argc,const char **argv) {
    @autoreleasepool {
        NSString *domain=NSBundle.mainBundle.bundleIdentifier;
        CHECK(argc==2 && [domain hasPrefix:@"local.flowquick.PrefsTest."]);
        NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
        SQModel *model=[[SQModel alloc] initWithPersistence:YES];
        auto &s=*model->state;
        const std::string stage=argv[1];
        if(stage=="once") {
            CHECK(testPunctuationKeys());
            printf("PASS macOS US key layout, apostrophe separator, paired single and double quotes\n");
            CHECK(s.phrases.empty() && s.counts.empty() && s.trials.empty());
            type(model,"qojd"); choose(model,"挑"); choose(model,"字");
            [model saveVocabulary];
            CHECK(s.phrases.empty() && s.trials.size()==1);
            CHECK(![prefs objectForKey:@"PersonalPhrases"]);
            // Simulate an old release that did save a one-off by mistake.
            [prefs setObject:@{@"qojd|挑字":@[@10,@1]} forKey:@"PersonalPhrases"];
        } else if(stage=="teach") {
            CHECK(s.phrases.empty() && s.trials.empty() && s.counts.size()==2);
            for(int i=0;i<2;i++) {
                type(model,"qojd"); choose(model,"挑"); choose(model,"字");
                type(model,"yrdeqnjd"); choose(model,"這樣"); choose(model,"打字");
                if(!i) {
                    [model saveVocabulary];
                    CHECK(s.phrases.empty() && s.trials.size()==2);
                    CHECK(![prefs objectForKey:@"PersonalPhrases"]);
                }
            }
            CHECK(s.phrases.size()==2 && s.phrases.at("qojd|挑字").uses==2);
            type(model,"privateExample"); [model input:"0"];
            type(model,"cancelExample"); [model input:"esc"];
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.45]];
            CHECK([prefs dictionaryForKey:@"PersonalPhrases"].count==2);
            CHECK([prefs dictionaryForKey:@"ChoiceCounts"].count==4);
            s.extensions=false; s.missing=true; [model saveSettings];
        } else if(stage=="reload") {
            CHECK(!s.extensions && s.missing && s.learnPhrases);
            CHECK(s.phrases.size()==2 && s.counts.size()==4);
            type(model,"qojd"); CHECK(s.choices.front().text=="挑字");
            [model removeKeys:@[@"qojd|挑字"] phrases:YES];
            CHECK(s.choices.front().text=="提案" && s.phrases.size()==1 && s.counts.size()==4);
            CHECK(s.phrases.count("yrdeqnjd|這樣打字"));
        } else if(stage=="delete-rank") {
            CHECK(s.phrases.size()==1 && s.counts.size()==4);
            CHECK(!s.phrases.count("qojd|挑字"));
            [model removeKeys:@[@"qo|挑"] phrases:NO];
            CHECK(s.counts.size()==3 && s.counts.count("jd|字"));
        } else if(stage=="verify") {
            CHECK(s.phrases.size()==1 && s.counts.size()==3 && !s.counts.count("qo|挑"));
            CHECK(s.phrases.count("yrdeqnjd|這樣打字"));
            [prefs removePersistentDomainForName:domain];
        } else return 2;
        [prefs synchronize];
        printf("PASS isolated preferences %s\n",stage.c_str());
    }
}
