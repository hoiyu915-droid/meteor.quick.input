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
// Run the interactive probe sequence through the AppKit model in isolation.
// No foreground window, events, system input switch or user preferences.
static bool testAssociationSequence() {
    SQModel *model=[[SQModel alloc] initWithPersistence:NO];
    std::string output;
    auto key=[&](const std::string &k) {
        auto result=[model input:k];
        output+=result.insert;
        return result.handled;
    };
    type(model,"ha");
    if(!key("3") || output!="香" || !model->state->marked().empty()) return false;
    if(!key(" ") || model->state->page()!=1 || !key("previous") || model->state->page()!=0) return false;
    for(char k:std::string("11,opii11,onmk11111.1")) if(!key(std::string(1,k))) return false;
    return output=="香港人，怎麼樣，今天天氣很好。" && model->state->marked().empty() &&
        model->state->choices.empty() && model->state->phrases.empty();
}
// These events go only to the isolated model. A test counter can simulate
// shortcuts consumed before the input method receives a key or mouse event.
@interface TapModel : SQModel
@property(nonatomic) uint64_t activity;
@end
@implementation TapModel
- (uint64_t)shortcutEventCount { return self.activity; }
@end
static bool testModifierTaps() {
    TapModel *m=[[TapModel alloc] initWithPersistence:NO];
    auto flags=[&](UInt16 code,NSUInteger f,double time) {
        NSEvent *e=[NSEvent keyEventWithType:NSEventTypeFlagsChanged location:NSZeroPoint
            modifierFlags:f timestamp:time windowNumber:0 context:nil characters:@""
            charactersIgnoringModifiers:@"" isARepeat:NO keyCode:code];
        return [m observeModifierTap:e];
    };
    constexpr auto shift=NSEventModifierFlagShift, ctrl=NSEventModifierFlagControl;
    if(!m.leftShiftEnabled || !m.controlEnabled) return false;
    if(flags(kVK_RightShift,shift,10) || flags(kVK_RightShift,0,10.1)) return false;
    if(flags(0,shift,10) || flags(0,0,10.1)) return false;
    for(UInt16 code:{kVK_Shift,kVK_Control,kVK_RightControl}) {
        const bool isCtrl=code!=kVK_Shift;
        const auto mask=isCtrl?ctrl:shift;
        const UInt16 opposite=isCtrl?(code==kVK_Control?kVK_RightControl:kVK_Control):kVK_RightShift;
        auto down=[&]{return flags(code,mask,10);};
        auto up=[&]{return flags(code,0,10.1);};
        if(up() || down() || !up() || up()) return false;
        if(down() || !flags(code,0,10.3) || down() || flags(code,0,10.301) || down() || flags(code,0,9.9)) return false;
        if(down() || down() || !up() || up()) return false;
        if(down() || flags(code,mask,10.25) || flags(code,0,10.4)) return false;
        if(down() || flags(opposite,0,10.1)) return false;
        if(down() || flags(opposite,mask,10.02) || flags(opposite,mask,10.04) || up()) return false;
        if(flags(opposite,mask,10) || down() || flags(opposite,mask,10.05) || up()) return false;
        if(down() || flags(opposite,mask,10.02) || flags(code,mask,10.04) || flags(opposite,0,10.1)) return false;
        if(down()) return false;
        [m cancelModifierTap];
        if(up()) return false;
        if(down()) return false;
        [m syncSettings];
        if(up()) return false;
        for(auto other:{shift,ctrl,NSEventModifierFlagCommand,NSEventModifierFlagFunction,NSEventModifierFlagOption}) {
            if(other==mask) continue;
            const UInt16 otherKey=other==shift?kVK_Shift:other==ctrl?kVK_Control:kVK_Command;
            if(flags(otherKey,other,9.9) || flags(code,mask|other,10) || flags(code,other,10.1) ||
               flags(otherKey,0,10.15)) return false;
            if(down() || flags(otherKey,mask|other,10.02) || flags(otherKey,mask,10.04) || up()) return false;
            if(down() || flags(otherKey,mask|other,10.02) || flags(code,other,10.04) ||
               flags(otherKey,0,10.1)) return false;
        }
        const UInt16 keyCodes[]={kVK_ANSI_A,kVK_ANSI_C,kVK_ANSI_1,kVK_Space,kVK_Return,kVK_LeftArrow,kVK_Escape};
        for(UInt16 keyCode:keyCodes) {
            NSEvent *key=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                modifierFlags:mask timestamp:10.04 windowNumber:0 context:nil characters:@"A"
                charactersIgnoringModifiers:@"a" isARepeat:NO keyCode:keyCode];
            if(down() || [m observeModifierTap:key] || up()) return false;
            if(isCtrl && !SQKey(key).empty()) return false;
        }
        for(auto type:{NSEventTypeLeftMouseDown,NSEventTypeRightMouseDown,NSEventTypeOtherMouseDown}) {
            NSEvent *click=[NSEvent mouseEventWithType:type location:NSZeroPoint modifierFlags:mask
                timestamp:10.04 windowNumber:0 context:nil eventNumber:1 clickCount:1 pressure:1];
            if(down() || [m observeModifierTap:click] || up()) return false;
        }
        if(isCtrl) {
            if(down()) return false;
            m.activity++;
            if(up()) return false;
        }
        m.leftShiftEnabled=isCtrl;
        m.controlEnabled=!isCtrl;
        if(down() || up()) return false;
        m.leftShiftEnabled=!isCtrl;
        m.controlEnabled=isCtrl;
        if(down() || !up()) return false;
        m.leftShiftEnabled=m.controlEnabled=YES;
    }
    return true;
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
bool testInputModes();
int main(int argc,const char **argv) {
    @autoreleasepool {
        NSString *domain=NSBundle.mainBundle.bundleIdentifier;
        CHECK(argc==2 && [domain hasPrefix:@"local.flowquick.PrefsTest."]);
        NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
        SQModel *model=[[SQModel alloc] initWithPersistence:YES];
        auto &s=*model->state;
        const std::string stage=argv[1];
        if(stage=="once") {
            CHECK(testInputModes());
            printf("PASS mode indicator, source, focus, settings, English passthrough and Chinese composition\n");
            CHECK(testModifierTaps());
            printf("PASS solo left Shift and both Controls, holds, overlaps, intercepted shortcuts, clicks, focus and settings\n");
            CHECK(testPunctuationKeys());
            CHECK(SQAttributes(nil,NSColor.labelColor)[NSForegroundColorAttributeName]);
            CHECK(testAssociationSequence());
            printf("PASS isolated model sequence, page turning, punctuation and continuous associations\n");
            CHECK(s.associations && s.variants && model.leftShiftEnabled && model.controlEnabled);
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
            model.leftShiftEnabled=NO;
            s.extensions=false; s.missing=true; s.associations=false; s.variants=true; [model saveSettings];
        } else if(stage=="reload") {
            CHECK(!s.extensions && s.missing && s.learnPhrases);
            CHECK(!s.associations && s.variants && !model.leftShiftEnabled && model.controlEnabled);
            type(model,"opii"); CHECK(s.choices.front().kind==Kind::Variant);
            [model input:"esc"];
            model.leftShiftEnabled=YES; model.controlEnabled=NO;
            s.associations=true; s.variants=false; [model saveSettings];
            CHECK(s.phrases.size()==2 && s.counts.size()==4);
            type(model,"qojd"); CHECK(s.choices.front().text=="挑字");
            [model removeKeys:@[@"qojd|挑字"] phrases:YES];
            CHECK(s.choices.front().text=="提案" && s.phrases.size()==1 && s.counts.size()==4);
            CHECK(s.phrases.count("yrdeqnjd|這樣打字"));
        } else if(stage=="delete-rank") {
            CHECK(s.associations && !s.variants && model.leftShiftEnabled && !model.controlEnabled);
            model.controlEnabled=YES; [model saveSettings];
            type(model,"opii");
            CHECK(std::none_of(s.choices.begin(),s.choices.end(),[](auto &c){return c.kind==Kind::Variant;}));
            [model input:"esc"];
            CHECK(s.phrases.size()==1 && s.counts.size()==4);
            CHECK(!s.phrases.count("qojd|挑字"));
            [model removeKeys:@[@"qo|挑"] phrases:NO];
            CHECK(s.counts.size()==3 && s.counts.count("jd|字"));
        } else if(stage=="verify") {
            CHECK(model.leftShiftEnabled && model.controlEnabled);
            CHECK(s.phrases.size()==1 && s.counts.size()==3 && !s.counts.count("qo|挑"));
            CHECK(s.phrases.count("yrdeqnjd|這樣打字"));
            type(model,"ha"); choose(model,"香");
            CHECK(s.associating() && s.marked().empty() && s.choices.front().text=="港");
            [model input:"1"]; CHECK(s.counts.at("haeu|香港")==1);
            [model input:"delete"]; [model saveVocabulary];
            CHECK(!s.counts.count("haeu|香港") && !s.associating());
            type(model,"onmk"); choose(model,"今天");
            for(int i=0;i<4;i++) [model input:"1"];
            CHECK(s.associationContext()=="今天天氣很好" && s.phrases.size()==1);
            [model saveVocabulary];
            NSData *json=[NSJSONSerialization dataWithJSONObject:[prefs persistentDomainForName:domain] options:0 error:nil];
            NSString *saved=[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
            CHECK(saved.length && ![saved containsString:@"今天天氣很好"]);
            SQModel *another=[[SQModel alloc] initWithPersistence:YES];
            CHECK(!another->state->associating() && another->state->associationContext().empty());
            [prefs removePersistentDomainForName:domain];
        } else return 2;
        [prefs synchronize];
        printf("PASS isolated preferences %s\n",stage.c_str());
    }
}
