#include "../Engine/Quick.hpp"
#include <iostream>
#include <chrono>
#include <random>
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
int main() {
    auto before=chrono::steady_clock::now();
    Dictionary d("Build/Quick.tsv","Data/english.txt");
    auto start=chrono::steady_clock::now();
    cout<<"Loaded "<<d.size()<<" dictionary keys in "<<chrono::duration<double,milli>(start-before).count()<<" ms\n";
    for(auto t: vector<pair<string,string>>{{"onmk","今天"},{"mk","天"},{"hiao","我是"},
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
