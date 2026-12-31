#include "../Engine/Quick.hpp"
#include <iostream>
#include <chrono>
#include <fstream>
#include <random>
#include <sstream>
#include <cassert>
using namespace std;
using namespace quick;
static size_t checks=0;
#define EXPECT(cond) do { ++checks; if(!(cond)) { cerr<<"FAIL line "<<__LINE__<<" "<<#cond<<endl; return 1; } } while(false)
static void type(Session &s,const string &text) {
    for (auto c:text) { auto r=s.key(string(1,c)); assert(r.handled); }
}
static size_t findChoice(const vector<Choice>& choices,const string &wanted) {
    size_t i=0; for(auto &c:choices) { if(c.text==wanted) return i; i++; }
    return string::npos;
}
static int checkPredictionTables(const Dictionary &d,bool compareAll) {
    ifstream words("Build/Quick.tsv"), variants("Build/Variants.tsv"), rules("Build/Associations.tsv");
    EXPECT(words && variants && rules);
    string line,alt,code,text;
    size_t tested=0,firstPage=0,edges=0;
    unordered_set<string> forbidden,initials;
    while(getline(rules,line)) {
        istringstream fields(line);
        fields>>code;
        if(code=="-") while(fields>>text) forbidden.insert(text);
    }
    while(getline(variants,line)) {
        istringstream fields(line);
        EXPECT(fields>>alt>>code>>text);
        auto items=d.suggest(alt,{});
        auto pos=findChoice(items,text);
        EXPECT(pos!=string::npos && items[pos].used==alt.size());
        EXPECT(items[pos].code==code || items[pos].kind==Kind::Match);
        if(pos<9) ++firstPage;
        ++tested;
    }
    string previousCode;
    size_t compared=0;
    while(getline(words,line)) {
        text=line.substr(line.find_last_of('\t')+1);
        size_t size=static_cast<unsigned char>(text[0])>=240?4:3;
        if(text.size()>size) initials.insert(text.substr(0,size));
        if(!compareAll) continue;
        code=line.substr(0,line.find('\t'));
        if(code==previousCode) continue;
        previousCode=code;
        auto before=d.suggest(code,{},true,true,true,true,nullptr,false);
        auto after=d.suggest(code,{});
        EXPECT(!before.empty() && !after.empty());
        if(before.front().text!=after.front().text) cerr<<"Changed first candidate: "<<code<<"\n";
        EXPECT(before.front().text==after.front().text && before.front().used==after.front().used);
        ++compared;
    }
    EXPECT(tested && !forbidden.empty() && initials.size()>5000);
    for(const auto &first:initials) {
        unordered_set<string> seen;
        for(const auto &item:d.associate(first,{})) {
            EXPECT(item.used==0 && item.kind==Kind::Association && item.chars==1);
            EXPECT((item.text.size()==3 || item.text.size()==4) && seen.insert(item.text).second);
            EXPECT(!forbidden.count(first) && !forbidden.count(item.text) && !forbidden.count(first+item.text));
            ++edges;
        }
    }
    cout<<"PASS "<<tested<<" aliases ("<<firstPage<<" on page one), "<<initials.size()
        <<" phrase initials and "<<edges<<" next characters\n";
    if(compareAll) {
        EXPECT(compared==d.size());
        cout<<"PASS first candidates unchanged for all "<<compared<<" codes\n";
    }
    return 0;
}
int main(int argc,char **argv) {
    if(argc>2 || (argc==2 && string(argv[1])!="--all-codes")) return 2;
    auto before=chrono::steady_clock::now();
    Dictionary d("Build/Quick.tsv","Data/english.txt");
    auto start=chrono::steady_clock::now();
    cout<<"Loaded "<<d.size()<<" dictionary keys in "<<chrono::duration<double,milli>(start-before).count()<<" ms\n";
    if(checkPredictionTables(d,argc==2)) return 1;
    for(auto t: vector<pair<string,string>>{{"onmk","今天"},{"mk","天"},{"hiao","我是"},{"yrao","這是"},
        {"yrdeqnjd","這樣"},{"qnjd","打字"},{"qnkd","打架"},{"ab","明"},{"a'b","日月"},
        {"on'mk","今天"},{"haeu","香港"},{"ofvd","你好"},{"hibeof","我愛你"},{"abmk","明天"},
        {"tcwdcisr","蘋果公司"},{"jnohei","輸入法"},{"onmkMac","今天Mac"},{"onmkmeeting","今天meeting"},
        {"meetingonmk","meeting今天"},{"onmkMacofvd","今天Mac你好"},{"Maconmk","Mac今天"},
        {"hello","hello"},{"Hello","Hello"},{"OpenAI","OpenAI"}}) {
        auto result=d.suggest(t.first,{});
        EXPECT(!result.empty());
        if(result[0].text!=t.second)cerr<<t.first<<" -> "<<result[0].text<<endl;
        EXPECT(result[0].text==t.second);
        EXPECT(findChoice(result,t.first)!=string::npos);
    }
    EXPECT(roots("hiao")=="竹戈日人");
    EXPECT(roots("yrdeqnjd")=="卜口木水手弓十木");
    EXPECT(findChoice(d.suggest("ab",{}),"日月")<9);
    EXPECT(findChoice(d.suggest("hiao",{}),"凡是")==1);
    EXPECT(findChoice(d.suggest("qnkd",{}),"打字")<9);
    EXPECT(findChoice(d.suggest("qnkd",{},false),"打字")==string::npos);
    EXPECT(findChoice(d.suggest("a'b",{}),"明")==string::npos);
    EXPECT(findChoice(d.suggest("yrdeqnjd",{}),"這樣打字")<9);
    EXPECT(findChoice(d.suggest("onmkmkodhvvd",{}),"今天天氣很好")<9);
    for(const auto &pair:vector<pair<string,string>>{{"onmk","今天"},{"hiao","我是"},
        {"ofvd","你好"},{"qnjd","打字"},{"yrde","這樣"},{"jnohei","輸入法"}}) {
        for(size_t i=0;i<pair.first.size();i++) {
            string incomplete=pair.first;
            incomplete.erase(i,1);
            auto choices=d.suggest(incomplete,{});
            const size_t pos=findChoice(choices,pair.second);
            if(pos>=9) cerr<<"Off first page "<<incomplete<<" -> "<<pair.second<<" rank "<<pos+1<<endl;
            EXPECT(pos<9); EXPECT(choices[pos].used==incomplete.size());
            EXPECT(choices[pos].kind==Kind::Missing); EXPECT(choices[pos].code==pair.first);
        }
    }
    EXPECT(findChoice(d.suggest("onm",{},true,true,false,false),"今天")==string::npos);
    EXPECT(findChoice(d.suggest("yrdeqjd",{}),"這樣打字")<9);
    EXPECT(findChoice(d.suggest("yrdqnjd",{}),"這樣打字")<9);
    EXPECT(findChoice(d.suggest("on'm",{}),"今天")<9);
    EXPECT(findChoice(d.suggest("o'nm",{}),"今天")==string::npos);
    auto root=d.suggest("m",{});
    EXPECT(root.size()>=9 && root.front().text=="一");
    EXPECT(findChoice(root,"不")<9 && findChoice(root,"一個")<9);
    EXPECT(findChoice(d.suggest("on",{}),"今天")<9);
    EXPECT(findChoice(d.suggest("on",{},true,true,true,false),"今天")==string::npos);
    EXPECT(d.suggest("m",{},true,true,true,false).size()==2);
    Counts adapted;
    PhraseBook book;
    Session personal(d,adapted,&book);
    auto chooseText=[](Session &run,const string &word) {
        return run.choose(findChoice(run.choices,word));
    };
    // Character-specific alternate roots must not turn every O into H.
    for(auto &pair:vector<pair<string,string>>{{"opii","怎麼"},{"op'ii","怎麼"},
            {"opde","怎樣"},{"opiide","怎麼樣"},{"opiiyj","怎麼辦"}}) {
        auto alt=d.suggest(pair.first,{},false,false,false,false);
        EXPECT(alt.front().text==pair.second && alt.front().kind==Kind::Variant);
        EXPECT(alt.front().used==pair.first.size() && alt.front().code.rfind("hp",0)==0);
        EXPECT(alt.front().learnKey==alt.front().code+"|"+pair.second);
        EXPECT(findChoice(alt,pair.first)!=string::npos);
    }
    EXPECT(d.suggest("hpii",{}).front().kind==Kind::Match);
    EXPECT(d.suggest("hpii",{}).front().text=="怎麼");
    EXPECT(d.suggest("op",{}).front().text=="化");
    EXPECT(findChoice(d.suggest("op",{}),"人心")<9 && findChoice(d.suggest("op",{}),"怎")<9);
    EXPECT(findChoice(d.suggest("o'pii",{}),"怎麼")==string::npos);
    EXPECT(findChoice(d.suggest("opii",{},true,true,true,true,nullptr,false),"怎麼")==string::npos);
    EXPECT(d.suggest("opiiMac",{}).front().text=="怎麼Mac");
    EXPECT(findChoice(d.suggest("onmk",{}),"今天")==0);
    // Different full forms, generation-specific readings and plausible
    // mis-splits. The user still sees the canonical code of the chosen word.
    for(auto &pair:vector<pair<string,string>>{{"oshu","乍看"},{"uelk","函數"},{"ychi","贏得"},
            {"mtib","豆腐"},{"bfojii","為什麼"},{"viym","線上"},{"yryv","這裡"},
            {"pchi","真的"},{"ippn","能夠"},{"onhq","今年"},{"oqvs","牛奶"},
            {"myhj","下午"},{"himk","每天"},{"ouhm","先生"},{"qubu","看見"},
            {"ququ","看看"},{"osqu","乍看"},{"hihq","每年"},{"hi'hq","每年"}}) {
        auto items=d.suggest(pair.first,{});
        size_t index=findChoice(items,pair.second);
        EXPECT(index<9 && items[index].kind==Kind::Variant && items[index].used==pair.first.size());
        auto native=d.suggest(items[index].code,{},true,true,true,true,nullptr,false);
        EXPECT(findChoice(native,pair.second)!=string::npos);
    }
    EXPECT(d.suggest("onhq",{}).front().text=="創舉");
    EXPECT(d.suggest("wkbf",{}).front().text=="默然");
    EXPECT(d.suggest("bfojii",{}).front().text=="為什麼");
    EXPECT(findChoice(d.suggest("hiao",{}),"每日")>=9);
    EXPECT(findChoice(d.suggest("h'ihq",{}),"每年")==string::npos);
    EXPECT(findChoice(d.suggest("onmk",{}),"今次")==string::npos);
    EXPECT(findChoice(d.suggest("hior",{}),"我係")==string::npos);
    for(auto &input:vector<string>{"","A","Mac今天","今天Mac","你好嗎","我哋","唔","佢"})
        EXPECT(d.associate(input,{}).empty());
    EXPECT(d.associate("嗎",{}).front().text=="啡");
    EXPECT(d.associate("關",{}).front().text=="係");
    EXPECT(d.associate("食",{}).front().text=="物");
    EXPECT(d.suggest("hird",{}).front().text=="我哋");
    for(auto &code:vector<string>{"hi","of","hir","ofr"})
        for(auto &c:d.suggest(code,{})) if(c.kind==Kind::Extension)
            EXPECT(c.text!="我哋" && c.text!="你哋" && c.text!="我係" && c.text!="你係");
    PhraseBook slang{{"hird|我哋",{"hird","我哋",10,100}}};
    EXPECT(d.validPhrase(slang.begin()->second));
    for(auto &item:vector<pair<string,string>>{{"我","哋"},{"我","係"},{"你","哋"},{"你","係"},
            {"今","次"},{"好","嘅"},{"多謝","晒"},{"聽","日"},{"返","工"},{"返","屋"},
            {"食","飯"},{"點","解"},{"呢","個"},{"屋","企"},{"香港人","嘅"}}) {
        auto options=d.associate(item.first,{{"hird|我哋",100}},&slang);
        EXPECT(findChoice(options,item.second)==string::npos);
    }
    PhraseBook trained{{"qojd|挑字",{"qojd","挑字",10,1}}};
    // 「挑字眼」 already offers 字 far down the list without any learning.
    auto baseRank=findChoice(d.associate("挑",{}),"字");
    EXPECT(baseRank>0 && findChoice(d.associate("挑",{},&trained),"字")==baseRank);
    trained.begin()->second.uses=2;
    EXPECT(d.associate("挑",{},&trained).front().text=="字");
    for(auto &context:vector<string>{"香","香港","香港人","今天","怎麼","一","關","新年","挑","我們"}) {
        unordered_set<string> seen;
        auto options=d.associate(context,{});
        EXPECT(!options.empty());
        for(const auto &c:options) {
            EXPECT(c.kind==Kind::Association && c.used==0 && c.chars==1);
            EXPECT(seen.insert(c.text).second && (c.text.size()==3 || c.text.size()==4));
        }
    }
    Counts freq; Session chain(d,freq);
    auto selectFresh=[&](const string &code,const string &word) {
        chain.reset(); type(chain,code); return chooseText(chain,word);
    };
    EXPECT(selectFresh("ha","香").insert=="香");
    EXPECT(chain.associating() && chain.marked().empty() && chain.raw.empty());
    EXPECT(chain.choices.front().text=="港" && findChoice(chain.choices,"水")<9);
    EXPECT(chain.pages()>1 && !freq.count("haeu|香港"));
    chain.spaceSelectsFirst=true;
    EXPECT(chain.key(" ").insert.empty() && chain.page()==1);
    EXPECT(chain.key("previous").handled && chain.page()==0);
    EXPECT(chain.key("previous").handled && chain.page()+1==chain.pages());
    EXPECT(chain.key("next").handled && chain.page()==0);
    EXPECT(chain.key("1").insert=="港" && freq.at("haeu|香港")==1);
    EXPECT(chain.associationContext()=="香港" && chain.choices.front().text=="人");
    EXPECT(chain.key("1").insert=="人" && chain.associationContext()=="香港人");
    EXPECT(chain.associating() && chain.marked().empty() && chain.phrases.empty() && chain.trials.empty());
    auto escape=chain.key("esc");
    EXPECT(escape.handled && !escape.cancelled && escape.insert.empty() && !chain.associating());
    EXPECT(!chain.key("1").handled && chain.associationContext().empty());
    selectFresh("rf","嗎"); EXPECT(chain.pages()==1 && !chain.key(" ").handled && !chain.associating());
    selectFresh("rf","嗎"); EXPECT(!chain.key("9").handled && !chain.associating());
    selectFresh("ha","香"); EXPECT(chain.key("1").insert=="港");
    EXPECT(freq.at("haeu|香港")==2);
    auto erase=chain.key("delete");
    EXPECT(!erase.handled && erase.learn=="haeu|香港" && freq.at("haeu|香港")==1);
    EXPECT(!chain.associating() && chain.key("delete").learn.empty());
    for(const string key:{"return","right","left","0","raw"}) {
        selectFresh("ha","香");
        auto pass=chain.key(key);
        EXPECT(!pass.handled && pass.insert.empty() && !chain.associating() && chain.choices.empty());
    }
    selectFresh("ha","香"); EXPECT(chain.finish().insert.empty() && !chain.associating());
    selectFresh("ha","香"); EXPECT(chain.key(",").handled && chain.marked()=="，");
    EXPECT(chain.key("2").insert=="," && !chain.associating());
    selectFresh("ha","香"); EXPECT(chain.key("o").insert.empty() && chain.raw=="o");
    type(chain,"nmkMac"); EXPECT(chain.key("1").insert=="今天Mac" && !chain.associating());
    selectFresh("ha","香"); type(chain,"Mac"); EXPECT(chain.key("0").insert=="Mac" && !chain.associating());
    selectFresh("ha","香"); EXPECT(chain.key("`").handled && chain.latin && !chain.associating());
    EXPECT(!chain.key("a").handled && chain.key("esc").handled);
    selectFresh("yrdeqnjd","這樣"); EXPECT(chain.raw=="qnjd" && !chain.associating());
    EXPECT(chain.key("1").insert=="打字" && chain.associating());
    chain.associations=false; chain.refresh(); EXPECT(chain.choices.empty());
    EXPECT(selectFresh("opii","怎麼").insert=="怎麼" && !chain.associating());
    EXPECT(freq.count("hpii|怎麼") && !freq.count("opii|怎麼"));
    chain.associations=true; chain.variants=false;
    type(chain,"opii"); EXPECT(findChoice(chain.choices,"怎麼")==string::npos);
    chain.variants=true; chain.refresh(); EXPECT(chain.choices.front().text=="怎麼");
    EXPECT(chain.key("1").insert=="怎麼" && chain.key("1").insert=="樣");
    chain.learning=false; chain.spaceSelectsFirst=false;
    auto beforeChain=freq;
    for(auto &test:vector<pair<string,vector<string>>>{{"hion",{"我們","一","起","去","吃","飯"}},
            {"onmk",{"今天","天","氣","很","好"}},{"of",{"你","好","嗎"}},{"opii",{"怎麼","樣"}}}) {
        chain.reset(); type(chain,test.first);
        for(const auto &expected:test.second) {
            EXPECT(chain.key("1").insert==expected);
            EXPECT(chain.raw.empty() && chain.marked().empty());
        }
    }
    EXPECT(freq==beforeChain);
    EXPECT(d.associate("新年",{}).front().text=="快" && d.associate("新年快",{}).front().text=="樂");
    EXPECT(d.associate("明天幾點",{}).front().text=="見");
    EXPECT(d.associate("我想",{}).front().text=="知" && d.associate("我想知",{}).front().text=="道");
    chain.clearTrials(); selectFresh("vd","好");
    for(int i=0;i<120;i++) {
        EXPECT(chooseText(chain,"好").insert=="好" && chain.associating());
        EXPECT(chain.associationContext().size()<=9*string("好").size());
    }
    EXPECT(chain.trials.empty() && chain.phrases.empty());
    EXPECT(findChoice(d.suggest("qojd",{}),"挑字")==string::npos);
    for(int i=1;i<=2;i++) {
        type(personal,"qojd");
        EXPECT(personal.choices.front().text=="提案");
        EXPECT(findChoice(personal.choices,"挑")<9);
        EXPECT(chooseText(personal,"挑").insert=="挑");
        EXPECT(personal.raw=="jd");
        auto picked=chooseText(personal,"字");
        EXPECT(picked.insert=="字" && picked.phrasesChanged==(i==2) && personal.raw.empty());
        if(i==1) {
            EXPECT(book.empty() && personal.trials.size()==1);
            EXPECT(findChoice(d.suggest("qojd",adapted,true,true,true,true,&book),"挑字")==string::npos);
        } else EXPECT(book.at("qojd|挑字").uses==2 && personal.trials.empty());
    }
    EXPECT(book.size()==1);
    EXPECT(d.validPhrase(book.at("qojd|挑字")));
    EXPECT(!d.validPhrase({"qojd","挑字",15,1}));
    EXPECT(!d.validPhrase({"qojd","今天",10,1}));
    EXPECT(!d.validPhrase({"qojd","A",10,1}));
    Session again(d,adapted,&book);
    type(again,"qojd"); EXPECT(again.choices.front().text=="挑字");
    EXPECT(findChoice(again.choices,"提案")<9);
    EXPECT(again.key("1").insert=="挑字"); EXPECT(book.at("qojd|挑字").uses==3);
    EXPECT(!adapted.count("qojd|挑字"));
    type(again,"qo'jd"); EXPECT(again.choices.front().text=="挑字"); again.key("esc");
    type(again,"q'ojd"); EXPECT(findChoice(again.choices,"挑字")==string::npos); again.key("esc");
    type(again,"qoj"); EXPECT(findChoice(again.choices,"挑字")<9); again.key("esc");
    type(again,"yrdeqojd"); EXPECT(findChoice(again.choices,"這樣挑字")<9); again.key("esc");
    again.learnPhrases=false;
    type(again,"qojd"); EXPECT(again.choices.front().text=="提案");
    chooseText(again,"挑"); chooseText(again,"字"); EXPECT(book.at("qojd|挑字").uses==3);
    again.learnPhrases=true;
    for(int i=1;i<=2;++i) {
        type(again,"hi"); chooseText(again,"我"); type(again,"ao"); chooseText(again,"是");
        EXPECT(book.count("hiao|我是")==size_t(i==2));
    }
    type(again,"qo"); chooseText(again,"挑"); again.key(" "); type(again,"jd"); chooseText(again,"字");
    EXPECT(book.at("qojd|挑字").uses==3);
    again.reset(); type(again,"qo"); chooseText(again,"挑"); type(again,"jd"); chooseText(again,"字");
    EXPECT(book.at("qojd|挑字").uses==4);
    auto ncounts=adapted.size();
    book.erase("qojd|挑字");
    EXPECT(book.size()==1 && book.count("hiao|我是") && ncounts==adapted.size());
    type(again,"qojd"); EXPECT(again.choices.front().text=="提案"); again.key("esc");
    type(again,"onmkMac"); again.key("1"); type(again,"hello"); again.key("0");
    EXPECT(book.size()==1);
    PhraseBook legacy{{"qojd|挑字",{"qojd","挑字",10,1}}};
    EXPECT(findChoice(d.suggest("qojd",{},true,true,true,true,&legacy),"挑字")==string::npos);
    PhraseBook fresh;
    PhraseTrials pending;
    Session other(d,adapted,&fresh,&pending);
    auto separate=[&](Session &run) {
        type(run,"qojd"); chooseText(run,"挑"); return chooseText(run,"字");
    };
    EXPECT(!separate(other).phrasesChanged && fresh.empty() && pending.size()==1);
    EXPECT(!other.key("delete").handled && pending.empty());
    EXPECT(!separate(other).phrasesChanged && pending.size()==1);
    Session anotherClient(d,adapted,&fresh,&pending);
    EXPECT(separate(anotherClient).phrasesChanged && fresh.size()==1 && pending.empty());
    auto undo=anotherClient.key("delete");
    EXPECT(!undo.handled && undo.phrasesChanged && fresh.empty() && pending.size()==1);
    anotherClient.clearTrials();
    EXPECT(!separate(anotherClient).phrasesChanged && fresh.empty());
    anotherClient.reset(); anotherClient.forgetPhrase("qojd|挑字");
    EXPECT(pending.empty() && fresh.empty());
    Counts counts; Session s(d,counts);
    type(s,"yrdeqnjd"); EXPECT(s.key("1").insert=="這樣"); EXPECT(s.raw=="qnjd");
    EXPECT(s.key("return").insert=="打字"); EXPECT(s.raw.empty());
    type(s,"yrde'qnjd"); EXPECT(s.key("1").insert=="這樣"); EXPECT(s.raw=="qnjd");
    EXPECT(s.key("esc").cancelled); EXPECT(s.raw.empty());
    type(s,"hi"); EXPECT(s.choices[0].text=="的"); EXPECT(s.choices[1].text=="我");
    EXPECT(s.pages()>2); auto tenth=s.choices[9].text;
    s.key(" "); EXPECT(s.page()==1); EXPECT(s.choices[s.selected].text==tenth); EXPECT(s.raw=="hi");
    s.key("previous"); EXPECT(s.page()==0);
    s.key("next"); EXPECT(s.page()==1); s.key("previous"); EXPECT(s.page()==0);
    s.spaceSelectsFirst=true; EXPECT(s.key(" ").insert=="的"); s.spaceSelectsFirst=false;
    counts.clear(); type(s,"hi");
    s.key("right"); EXPECT(s.selected==1); EXPECT(s.key("return").insert=="我");
    type(s,"hi"); EXPECT(s.choices[0].text=="我"); s.key("esc");
    s.learning=false; type(s,"hi"); EXPECT(s.choices[0].text=="的");
    s.key("next"); EXPECT(s.key("1").insert==tenth);
    type(s,"onmk"); EXPECT(s.key("delete").handled); EXPECT(s.raw=="onm");
    s.key("k"); EXPECT(s.key("0").insert=="onmk");
    type(s,"Hello"); EXPECT(s.key(" ").insert=="Hello ");
    type(s,"onmk"); EXPECT(s.key(",").insert=="今天" && s.marked()=="，");
    EXPECT(s.punctuating() && s.choices[1].text==",");
    EXPECT(s.key("h").insert=="，" && s.raw=="h");
    type(s,"iao"); EXPECT(s.key("1").insert=="我是");
    EXPECT(s.key(",").handled && s.marked()=="，"); EXPECT(s.key("2").insert==",");
    type(s,"yrdeqnjd"); EXPECT(s.key(".").insert=="這樣打字" && s.marked()=="。");
    EXPECT(s.key("return").insert=="。");
    type(s,"a'b"); EXPECT(s.key("1").insert=="日月");
    EXPECT(s.key("'").handled && s.marked()=="「");
    EXPECT(s.key("o").insert=="「"); type(s,"nmk"); EXPECT(s.key("1").insert=="今天");
    EXPECT(s.key("'").handled && s.marked()=="」"); EXPECT(s.key("1").insert=="」");
    EXPECT(s.key("\"").handled && s.marked()=="『");
    EXPECT(s.key("\"").insert=="『" && s.marked()=="』"); EXPECT(s.finish().insert=="』");
    EXPECT(s.key("<").handled && s.marked()=="《"); EXPECT(s.choose(3).insert=="〈");
    EXPECT(s.key(">").handled && s.marked()=="〉"); EXPECT(s.key("1").insert=="〉");
    EXPECT(s.key("!").handled && s.marked()=="！"); EXPECT(s.key("delete").cancelled && s.raw.empty());
    EXPECT(s.key(".").handled && s.key("right").handled && s.marked()=="."); EXPECT(s.key("return").insert==".");
    EXPECT(s.key(";").handled && s.key("esc").cancelled && !s.punctuating());
    EXPECT(s.key("?").handled && s.key("7").insert=="？7");
    EXPECT(s.key(".").handled && s.key("0").insert==".");
    EXPECT(s.key(",").handled && s.key(" ").insert=="，");
    for(char ch:string("!@#$%^&*()_-+=[]{};:'\"<>.,?/\\|~")) {
        string key(1,ch);
        EXPECT(s.key(key).handled && s.punctuating() && s.choices.size()<=9);
        EXPECT(s.marked()!=key && s.choices[1].text==key);
        auto pick=s.key("2");
        EXPECT(pick.insert==key && !pick.phrasesChanged && pick.learn.empty() && s.raw.empty());
    }
    type(s,"Mac"); EXPECT(s.key(".").insert=="Mac." && s.raw.empty());
    s.key("`"); EXPECT(!s.key(",").handled && !s.punctuating()); s.key("esc");
    EXPECT(!s.key(" ").handled);
    EXPECT(s.key("`").handled); EXPECT(!s.key("h").handled); EXPECT(s.key("esc").handled);
    EXPECT(!s.latin); EXPECT(!s.key("9").handled);
    {
        Counts blank;
        Session direct(d,blank);
        EXPECT(direct.key("modifierTap").handled && direct.latin);
        for(char ch:string("Hello, Mac! 123. test@example.com / 'Quotes'")) {
            auto r=direct.key(string(1,ch));
            EXPECT(!r.handled && r.insert.empty() && direct.raw.empty() && direct.choices.empty());
        }
        EXPECT(direct.key("modifierTap").handled && !direct.latin);
        type(direct,"onmk");
        EXPECT(direct.choices.front().text=="今天");
        auto unconverted=direct.key("modifierTap");
        EXPECT(unconverted.insert=="onmk" && unconverted.learn.empty() && direct.latin);
        EXPECT(direct.key("esc").handled && !direct.latin);
        type(direct,"iPhone");
        EXPECT(direct.key("modifierTap").insert=="iPhone" && direct.latin);
        EXPECT(direct.key("`").handled && !direct.latin);
        type(direct,"onmk");
        EXPECT(direct.key("`").insert=="今天" && direct.latin);
        EXPECT(blank.empty() && direct.phrases.empty() && direct.trials.empty());
        direct.key("modifierTap"); direct.key(",");
        EXPECT(direct.key("modifierTap").insert=="，" && direct.latin && direct.marked().empty());
        direct.key("modifierTap"); direct.key(","); direct.key("right");
        EXPECT(direct.key("modifierTap").insert=="," && direct.latin && direct.marked().empty());
        direct.key("esc"); type(direct,"onmk");
        EXPECT(direct.key("1").insert=="今天" && direct.associating());
        EXPECT(direct.key("modifierTap").insert.empty() && direct.latin && !direct.associating());
        EXPECT(direct.key("modifierTap").handled && !direct.latin && direct.choices.empty());
        type(direct,"yrao");
        EXPECT(direct.marked()=="yrao" && direct.choices.front().text=="這是");
        EXPECT(direct.key("1").insert=="這是" && direct.marked().empty());
    }
    type(s,"hi"); size_t last=s.pages()-1; s.key("previous"); EXPECT(s.page()==last);
    s.key(" "); EXPECT(s.page()==0); s.key("esc");
    auto t=chrono::steady_clock::now();
    mt19937 rng(8652); string alphabet="abcdefghijklmnopqrstuvwxyz";
    for (int i=0;i<1500;i++) {
        string keys;
        for(int j=0,limit=1+rng()%20;j<limit;j++) {
            if(j!=0 && rng()%15==0) keys+="'";
            keys+=alphabet[rng()%26];
        }
        auto results=d.suggest(keys,counts);
        EXPECT(!results.empty());
        EXPECT(findChoice(results,keys)!=string::npos);
        unordered_set<string> seen;
        for(auto &c:results) {
            EXPECT(c.used>0 && c.used<=keys.size());
            EXPECT(!c.text.empty() && seen.insert(c.text).second);
        }
    }
    cout<<"PASS "<<checks<<" assertions. Mean lookup "<<chrono::duration<double,milli>(chrono::steady_clock::now()-t).count()/1500<<" ms\n";
}
