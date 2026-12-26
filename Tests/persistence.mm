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
int main(int argc,const char **argv) {
    @autoreleasepool {
        NSString *domain=NSBundle.mainBundle.bundleIdentifier;
        CHECK(argc==2 && [domain hasPrefix:@"local.flowquick.PrefsTest."]);
        NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
        SQModel *model=[[SQModel alloc] initWithPersistence:YES];
        auto &s=*model->state;
        const std::string stage=argv[1];
        if(stage=="teach") {
            CHECK(s.phrases.empty() && s.counts.empty());
            for(int i=0;i<2;i++) {
                type(model,"qojd"); choose(model,"挑"); choose(model,"字");
                type(model,"yrdeqnjd"); choose(model,"這樣"); choose(model,"打字");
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
