#include "Quick.hpp"
#include <cmath>
#include <fstream>
#include <sstream>
#include <stdexcept>

namespace quick {
using namespace std;
namespace {
bool lowerKey(char c) { return c>='a' && c<='z'; }
bool upperKey(char c) { return c>='A' && c<='Z'; }
bool letter(char c) { return lowerKey(c)||upperKey(c); }
string lowercase(string s) {
    for (char &c:s) if (upperKey(c)) c += 'a'-'A';
    return s;
}
int countBits(uint32_t n) { return __builtin_popcount(n); }
const unordered_map<char,string> nearby = [] {
    unordered_map<char,string> result;
    const string rows[] = {"qwertyuiop","asdfghjkl","zxcvbnm"};
    const double offsets[] = {0,0.25,0.75};
    for (int a=0;a<3;++a) for (size_t i=0;i<rows[a].size();++i) {
        for (int b=0;b<3;++b) for (size_t j=0;j<rows[b].size();++j) {
            const double dx=i+offsets[a]-j-offsets[b];
            if ((a==b && abs(dx)==1)||(abs(a-b)==1 && abs(dx)<=.76))
                result[rows[a][i]]+=rows[b][j];
        }
    }
    return result;
}();

// Each byte in clean corresponds to one key. end[i] points just past the
// consumed apostrophe, so selecting a prefix never leaves a stray separator.
struct Keys {
    string clean;
    vector<size_t> end{0};
    vector<bool> cut{false};
    explicit Keys(const string &src) {
        for (size_t i=0;i<src.size();++i) {
            if(src[i]=='\'') { cut.back()=true; end.back()=i+1; }
            else { clean+=src[i]; end.push_back(i+1); cut.push_back(false); }
        }
    }
    uint32_t required(size_t start, size_t length) const {
        uint32_t bits=0;
        for(size_t i=1;i<length;i++) if(cut[start+i]) bits|=1u<<(i-1);
        return bits;
    }
    // A supplied separator always falls on a character boundary, including
    // when the missing key touches the separator on either side.
    bool alignedAfterInsertion(size_t start, size_t length, size_t gap, uint32_t cuts) const {
        for(size_t i=1;i<length;++i) {
            if(!cut[start+i]) continue;
            uint32_t allowed=i==gap ? 3u<<(i-1) : 1u<<(i-1+(i>gap));
            if(!(cuts & allowed)) return false;
        }
        return true;
    }
};
struct Path {
    double value = -1e9;
    string text;
    bool chinese = false, latin = false;
    size_t steps = 0;
    string display;
    bool hasStandaloneRoot = false;
};
bool better(const Choice &a, const Choice &b) {
    if(a.score!=b.score) return a.score>b.score;
    if(a.used!=b.used) return a.used>b.used;
    return a.text<b.text;
}
}

string roots(const string &input) {
    static const char *names[]={"日","月","金","木","水","火","土","竹","戈","十","大","中","一",
                               "弓","人","心","手","口","尸","廿","山","女","田","難","卜","重"};
    string output;
    for (char c:input) {
        if(lowerKey(c)) output+=names[c-'a'];
        else if (c=='\'') output+=" · ";
        else output+=c;
    }
    return output;
}

Dictionary::Dictionary(const string &lexicon,const string &englishPath) {
    ifstream file(lexicon);
    if(!file) throw runtime_error("Cannot open Quick.tsv");
    table.reserve(150000);
    orderedCodes.reserve(150000);
    string line;
    while(getline(file,line)) {
        auto first=line.find('\t'), second=line.find('\t',first+1), third=line.find('\t',second+1);
        if(first==string::npos||second==string::npos||third==string::npos||first>20)
            throw runtime_error("Invalid dictionary row");
        const string key=line.substr(0,first);
        if(orderedCodes.empty()||orderedCodes.back()!=key) orderedCodes.push_back(key);
        table[key].push_back({line.substr(third+1),
            uint32_t(strtoul(line.c_str()+first+1,nullptr,10)),atoi(line.c_str()+second+1)});
    }
    if(table.size()<100000) throw runtime_error("Incomplete dictionary");
    if(!is_sorted(orderedCodes.begin(),orderedCodes.end()))
        sort(orderedCodes.begin(),orderedCodes.end());
    ifstream words(englishPath);
    while(getline(words,line)) {
        if(line.empty()||line[0]=='#') continue;
        istringstream parts(line);
        for(string w;parts>>w;) english.insert(w);
    }
    if(english.empty()) throw runtime_error("Cannot open english.txt");
    // Optional read-only macOS system spelling list. Never inspect user data.
    // Reserve two- and three-letter combinations for common Quick collisions.
    ifstream systemWords("/usr/share/dict/words");
    if(systemWords) {
        systemEnglish.reserve(210000);
        while(getline(systemWords,line)) {
            if(line.size()>=4 && line.size()<=28 && all_of(line.begin(),line.end(),letter))
                systemEnglish.insert(lowercase(line));
        }
    }
}

bool Dictionary::validPhrase(const Phrase &p) const {
    const size_t n=p.code.size();
    if(n<2 || n>12 || p.text.empty() || p.text.size()>24 || !p.uses || p.uses>10000 ||
       countBits(p.cuts)<2 || countBits(p.cuts)>6 || (p.cuts>>(n-1))!=1) return false;
    size_t start=0,offset=0;
    for(size_t i=0;i<n;++i) {
        if(!(p.cuts & (1u<<i))) continue;
        if(i+1-start>2) return false;
        auto found=table.find(p.code.substr(start,i+1-start));
        if(found==table.end()) return false;
        auto row=find_if(found->second.begin(),found->second.end(),[&](const Entry &e){
            return countBits(e.cuts)==1 && p.text.compare(offset,e.text.size(),e.text)==0;
        });
        if(row==found->second.end()) return false;
        start=i+1; offset+=row->text.size();
    }
    return offset==p.text.size();
}

vector<Choice> Dictionary::suggest(const string &input,const Counts &counts,
                                    bool corrections,bool mixed,bool missing,bool extensions,
                                    const PhraseBook *personal) const {
    if(input.empty()) return {};
    const Keys keys(input);
    const auto &s=keys.clean;
    const size_t n=s.size();
    if(n==0 || n>Session::limit) return {{input,input.size(),Kind::Literal,"",input,0,0}};
    vector<Choice> first, shortKeys, approximate, output, learned;
    vector<Path> path(n+1);
    path[n].value = 0;
    const string folded=lowercase(s);
    if(personal && personal->empty()) personal=nullptr;
    auto custom=[&](const string &key,const auto &visit) {
        if(!personal || key.size()<2 || key.size()>12) return;
        const string prefix=key+"|";
        for(auto it=personal->lower_bound(prefix);it!=personal->end() &&
            it->first.compare(0,prefix.size(),prefix)==0;++it) visit(it->second);
    };
    // Only explicit selections of existing vocabulary are learnt. The full
    // input string and assembled sentences are never passed to the store.
    auto bonus=[&](const string &id) {
        if (counts.empty()) return 0.0;
        auto it=counts.find(id);
        return it==counts.end()?0.0:min(16.0,2.8+3.4*log1p(double(it->second)));
    };
    // Viterbi over dictionary entries of every length. The UI keeps the
    // matched prefix as an independent option beside the full best path.
    for(size_t pos=n;pos-- >0;) {
        auto extend=[&](size_t len, const string &text, double cost, bool isLatin) {
            const Path &tail=path[pos+len];
            double score=cost+tail.value;
            if(score>path[pos].value) {
                string segment=isLatin?text:roots(s.substr(pos,len));
                path[pos]={score,text+tail.text,!isLatin||tail.chinese,isLatin||tail.latin,1+tail.steps,
                    segment+(tail.display.empty()?"":" ")+tail.display,
                    tail.hasStandaloneRoot || (!isLatin && len==1 && !keys.cut[pos] && !keys.cut[pos+len])};
            }
        };
        for(size_t len=1;len<=min<size_t>(20,n-pos);++len) {
            if(!lowerKey(s[pos+len-1])) break;
            const string key=s.substr(pos,len);
            const uint32_t req=keys.required(pos,len);
            custom(key,[&](const Phrase &p) {
                if(p.uses<2 || (p.cuts&req)!=req) return;
                const double weight=log1p(double(p.uses));
                extend(len,p.text,-2.6+min(2.0,weight),false);
                if(!pos) {
                    learned.push_back({p.text,keys.end[len],Kind::Personal,key+"|"+p.text,
                                    key,weight+len*.6+(len==n?6:0),countBits(p.cuts),p.cuts});
                }
            });
            auto found=table.find(key);
            if(found==table.end()) continue;
            for(const auto &row:found->second) {
                if((row.cuts & req)!=req) continue;
                int chars=countBits(row.cuts);
                string id=key+"|"+row.text;
                double weight=row.score/100.0+bonus(id);
                if(len==1 && n>1 && !keys.cut[pos+1] && !keys.cut[pos]) weight-=1.35;
                extend(len,row.text,weight,false);
                if (pos==0) {
                    // Single roots are still reachable on a separate key boundary.
                    Choice c{row.text,keys.end[len],Kind::Match,id,key,weight,chars,row.cuts};
                    if(chars==1) {
                        if(len==1 && n>1 && !keys.cut[1]) c.score-=12.0;
                        shortKeys.push_back(c);
                    }
                    else {
                        c.score+=1.65*double(len)-0.85*double(chars);
                        if(len==n) c.score+=1.6;
                        first.push_back(c);
                    }
                }
                if(pos!=0 && counts.empty()) break; // same continuation, sorted by score
            }
        }
        if(mixed) {
            for(size_t len=1;len<=min<size_t>(n-pos,32);++len) {
                if(len>1 && keys.cut[pos+len-1]) break;
                const string word=folded.substr(pos,len);
                const bool known=len>=3 && english.count(word);
                const bool spelled=len>=4 && systemEnglish.count(word);
                const bool cap=upperKey(s[pos]);
                const bool initial=cap && (pos+len==n||upperKey(s[pos+len])||keys.cut[pos+len]);
                if(known || spelled || initial || (cap && len==1)) {
                    double weight=known ? -3.0 : (spelled ? -6.5 : -4.0);
                    if(initial && !known && !spelled && len>1) weight-=1.20*double(len);
                    if(len==1 && !initial) weight-=1.8;
                    extend(len,s.substr(pos,len),weight,true);
                }
            }
        }
        // Unknown fragments remain recoverable, never silently discarded.
        if(path[pos].value < -1e8) extend(1,s.substr(pos,1),-19.5,true);
    }
    stable_sort(first.begin(),first.end(),better);
    stable_sort(shortKeys.begin(),shortKeys.end(),better);
    stable_sort(learned.begin(),learned.end(),better);
    const bool hasExactWord=any_of(first.begin(),first.end(),[&](const auto &c) { return c.used==input.size(); });
    const bool englishWord=mixed && n>=3 && s==input &&
        (english.count(folded) || (!hasExactWord && systemEnglish.count(folded)));
    const bool capital=any_of(s.begin(),s.end(),upperKey);
    const auto &best=path.front();
    const bool fullEnglish=mixed && (englishWord || (capital && !best.chinese));
    const bool bilingual=mixed && best.chinese && best.latin && best.value>-19.5;
    const bool predict=!capital && !fullEnglish && !bilingual && !keys.cut[n] && all_of(s.begin(),s.end(),lowerKey);
    vector<Choice> missingWords, extraChars, extraWords;
    // Look up the actual dictionary code with one inserted key. The user
    // only typed the shorter string, so the client consumes its byte length.
    // A split search can repair either half of a two-word composition.
    if(missing && predict && n>=3 && n<=39) {
        auto repair=[&](size_t start,size_t len,const Choice *other,bool before) {
            if(len<3 || len>=20) return;
            string probe=s.substr(start,len);
            for(size_t gap=0;gap<=len;++gap) {
                probe.insert(gap,1,'a');
                for(char ch='a';ch<='z';++ch) {
                    probe[gap]=ch;
                    if(!other) custom(probe,[&](const Phrase &p){
                        if(p.uses>=2 && keys.alignedAfterInsertion(start,len,gap,p.cuts))
                            missingWords.push_back({p.text,input.size(),Kind::Missing,"",probe,
                                -2.8+log1p(double(p.uses)),countBits(p.cuts),p.cuts});
                    });
                    auto found=table.find(probe);
                    if(found==table.end()) continue;
                    for(const auto &row:found->second) {
                        const int chars=countBits(row.cuts);
                        if(chars<2 || !keys.alignedAfterInsertion(start,len,gap,row.cuts)) continue;
                        string id=probe+"|"+row.text;
                        double score=row.score/100.0+bonus(id)+(gap==len?.22:0.0);
                        string text=row.text, code=probe;
                        if(other) {
                            if(score < -11.8) continue;
                            text=before ? other->text+text : text+other->text;
                            code=before ? other->code+code : code+other->code;
                            score+=other->score;
                            id.clear(); // do not memorise an assembled sentence
                        }
                        missingWords.push_back({text,input.size(),Kind::Missing,id,code,score,
                                                chars+(other?other->chars:0)});
                    }
                }
                probe.erase(gap,1);
            }
        };
        repair(0,n,nullptr,false);
        if(!hasExactWord && n>=6) {
            // Keep the highest-frequency matching neighbour. Never use an
            // invented word, cross an apostrophe or make a second correction.
            for(size_t len=3;len<=min<size_t>(20,n-3);++len) {
                if(n-len>=20) continue;
                for(bool before:{true,false}) {
                    size_t pos=before?0:n-len;
                    string k=s.substr(pos,len);
                    auto found=table.find(k);
                    if(found==table.end()) continue;
                    uint32_t req=keys.required(pos,len);
                    Choice other;
                    other.score=-11.8;
                    for(const auto &row:found->second) {
                        int chars=countBits(row.cuts);
                        if(chars<2 || (row.cuts&req)!=req) continue;
                        double score=row.score/100.0+bonus(k+"|"+row.text);
                        if(score>other.score) other={row.text,0,Kind::Match,"",k,score,chars};
                    }
                    if(!other.text.empty()) repair(before?len:0,n-len,&other,before);
                }
            }
        }
        stable_sort(missingWords.begin(),missingWords.end(),better);
    }

    // Search only the contiguous prefix range. One root can suggest frequent
    // characters plus phrases beginning with that root as a complete character.
    // Longer extensions favour completed roots and words over coincidental codes.
    if(extensions && predict && n<20) {
        const uint32_t req=keys.required(0,n);
        if(personal && n>=2) {
            for(auto it=personal->lower_bound(s);it!=personal->end() &&
                it->first.compare(0,n,s)==0;++it) {
                const auto &p=it->second;
                if(p.uses<2 || p.code.size()<=n || (p.cuts&req)!=req ||
                   (n>=3 && missing && p.code.size()==n+1)) continue;
                extraWords.push_back({p.text,input.size(),Kind::Extension,"",p.code,
                                      -2.8+log1p(double(p.uses)),countBits(p.cuts),p.cuts});
            }
        }
        auto it=lower_bound(orderedCodes.begin(),orderedCodes.end(),s);
        for(;it!=orderedCodes.end() && it->compare(0,n,s)==0;++it) {
            const string &code=*it;
            if(code.size()==n || code.size()>n+(n==1?2:4)) continue;
            for(const auto &row:table.at(code)) {
                if((row.cuts&req)!=req) continue;
                int chars=countBits(row.cuts);
                bool boundary=row.cuts & (1u<<(n-1));
                if(chars==1 && n!=1) continue;
                if(chars>1 && n<=2 && !boundary) continue;
                if(chars>1 && n>=3 && code.size()==n+1 && missing) continue;
                string id=code+"|"+row.text;
                double score=row.score/100.0+bonus(id)-2.0*(chars-1)
                             -.16*(code.size()-n)+(boundary?.75:0);
                if(score < -14.9) continue;
                auto &dest=chars==1?extraChars:extraWords;
                dest.push_back({row.text,input.size(),Kind::Extension,id,code,score,chars});
            }
        }
        stable_sort(extraChars.begin(),extraChars.end(),better);
        stable_sort(extraWords.begin(),extraWords.end(),better);
    }

    if(corrections && n>=4) {
        // Permit exactly one neighbouring QWERTY key in a multi-character
        // word, never a fuzzy single character or an English substitution.
        for(size_t len=4;len<=min<size_t>(n,10);++len) {
            if(len!=n && !keys.cut[len]) continue;
            string probe=s.substr(0,len);
            if(!all_of(probe.begin(),probe.end(),lowerKey)) break;
            const uint32_t req=keys.required(0,len);
            for(size_t i=0;i<len;i++) {
                char old=probe[i];
                for(char next:nearby.at(old)) {
                    probe[i]=next;
                    auto found=table.find(probe);
                    if(found==table.end()) continue;
                    for(const auto &row:found->second) {
                        int chars=countBits(row.cuts);
                        if(chars<2 || (row.cuts&req)!=req || row.score < -1240) continue;
                        const string id=probe+"|"+row.text;
                        approximate.push_back({row.text,keys.end[len],Kind::Corrected,id,probe,
                            row.score/100.0+bonus(id)+(i%2?2.5:0)+(i==len-1?2.0:0),chars});
                    }
                }
                probe[i]=old;
            }
        }
        stable_sort(approximate.begin(),approximate.end(),better);
    }

    unordered_set<string> seen;
    auto add=[&](const Choice &c) {
        if(!c.text.empty() && seen.insert(c.text).second) output.push_back(c);
    };
    Choice literal{input,input.size(),Kind::Literal,"",input,0,0};
    Choice combined{best.text,input.size(),Kind::Combined,"",best.display,best.value,0};
    auto offer=[&](const vector<Choice> &items,size_t count,size_t stop=8) {
        const size_t target=min(stop,output.size()+count);
        for(const auto &item:items) {
            if(output.size()>=target) break;
            add(item);
        }
    };
    const bool shortCode=n<=2 && !keys.cut[1];
    for(const auto &c:learned) if(c.used==input.size()) add(c);
    if(fullEnglish) add(literal);
    if(bilingual && !englishWord) add(combined);
    if(!capital) offer(learned,2,3);
    if(shortCode) {
        // "ab" has a very frequent single match (明) as well as 日·月.
        if(!shortKeys.empty()) {
            auto word=first.empty()?nullptr:&first.front();
            if(word && word->score-3.2>shortKeys.front().score) add(*word);
            add(shortKeys.front());
        }
        for(size_t i=0;i<min<size_t>(2,first.size());++i) add(first[i]);
        for(const auto &c:shortKeys) {
            if(output.size()>=(n==2 && !extraWords.empty()?7u:9u)) break;
            if(c.used==input.size()) add(c);
        }
        if(n==1) offer(extraChars,5,6);
        offer(extraWords,2,n==1?8:9);
        if(n==1) offer(extraChars,8,8);
        else for(const auto &c:shortKeys) {
            if(output.size()>=9) break;
            if(c.used==input.size()) add(c);
        }
    } else {
        for(size_t i=0;i<min<size_t>(3,first.size());++i) {
            if(i>0 && first[i].score < first[0].score-8.0) break;
            add(first[i]);
        }
        // When a prefix and a full result differ, the prefix consumes only
        // its own keystrokes. The caller will keep composing the suffix.
        const bool preferRepair=best.hasStandaloneRoot && !missingWords.empty() && best.steps>=3;
        if(!preferRepair && best.steps>1 && best.chinese && !best.latin && n>3 &&
           (!first.empty() && first.front().used<input.size())) add(combined);
        if((n==3 || !hasExactWord) && !missingWords.empty() &&
           (approximate.empty() || missingWords.front().score>=approximate.front().score-1.0))
            offer(missingWords,4,n==3?7:6);
        if(!first.empty() && first.front().used==input.size() && output.size()<5) {
            for(const auto &c:approximate) { if(output.size()>=5) break; add(c); }
        }
        if(!preferRepair && first.empty() && best.steps>1 && best.chinese && !best.latin && n>=4 &&
            (approximate.empty()||best.value>approximate.front().score-2.6)) add(combined);
        if(first.empty() && !approximate.empty() && !capital) add(approximate.front());
        if(!preferRepair && first.empty() && best.steps>1 && best.chinese && !best.latin && n>=4) add(combined);
        if(!missingWords.empty() && !hasExactWord && output.size()<4) offer(missingWords,2,4);
        if(!extraWords.empty() && (!output.empty() || shortKeys.empty())) offer(extraWords,2,6);
        if(hasExactWord && output.size()<4 && !missingWords.empty()) offer(missingWords,1,4);
        for(const auto &c:shortKeys) {
            if(output.size()>=8) break;
            if(c.used>=2 || keys.cut[1]) add(c);
        }
    }
    // Guarantee a raw English option. 0 or Shift-Return always inserts it,
    // even if the candidate bar is on another page.
    if(!shortCode && output.size()>8 && !seen.count(input)) {
        output.insert(output.begin()+8,literal); seen.insert(input);
    } else add(literal);
    for(const auto &c:first) add(c);
    for(const auto &c:learned) add(c);
    for(const auto &c:approximate) add(c);
    offer(missingWords,12,output.size()+12);
    offer(extraChars,9,output.size()+9);
    offer(extraWords,8,output.size()+8);
    for(const auto &c:shortKeys) add(c);
    if(!hasExactWord && best.chinese && !best.latin) add(combined);
    return output;
}

namespace {
// The first slot is the usual Chinese form. Slot 2 always preserves the
// physical key. Matching open and close signs stay together on the same page.
const unordered_map<string,vector<string>> symbols={
    {",",{"，",",","、","「","」","『","』","（","）"}},
    {".",{"。",".","．","…","⋯","・"}},
    {"?",{"？","?"}}, {"!",{"！","!"}}, {":",{"：",":"}}, {";",{"；",";"}},
    {"'",{"「","'","」","『","』","‘","’","“","”"}},
    {"\"",{"『","\"","』","「","」","“","”","‘","’"}},
    {"<",{"《","<","》","〈","〉","「","」","【","】"}},
    {">",{"》",">","《","〉","〈","」","「","】","【"}},
    {"[",{"「","[","」","『","』","【","】","〔","〕"}},
    {"]",{"」","]","「","』","『","】","【","〕","〔"}},
    {"{",{"『","{","』","「","」","｛","｝","【","】"}},
    {"}",{"』","}","『","」","「","｝","｛","】","【"}},
    {"(",{"（","(","）","【","】","〔","〕","［","］"}},
    {")",{"）",")","（","】","【","〕","〔","］","［"}},
    {"/",{"／","/","、"}}, {"\\",{"、","\\","＼"}}, {"|",{"｜","|"}},
    {"-",{"－","-","—","–","……","——"}}, {"_",{"＿","_"}}, {"+",{"＋","+","±"}},
    {"=",{"＝","=","≠","≈"}}, {"~",{"～","~"}}, {"@",{"＠","@"}}, {"#",{"＃","#"}},
    {"$",{"＄","$","￥","€","£"}}, {"%",{"％","%","‰"}}, {"^",{"＾","^"}},
    {"&",{"＆","&"}}, {"*",{"＊","*","×","※"}}
};
const unordered_map<string,string> pairs={
    {"「","」"},{"『","』"},{"‘","’"},{"“","”"},{"《","》"},{"〈","〉"},
    {"【","】"},{"（","）"},{"〔","〕"},{"［","］"},{"｛","｝"}
};
}
void Session::acceptMark(const string &text) {
    // Only track brackets chosen here. Never inspect surrounding app text.
    if(!closingMarks.empty() && closingMarks.back()==text) closingMarks.pop_back();
    else if(auto open=pairs.find(text);open!=pairs.end()) {
        if(closingMarks.size()>=16) closingMarks.erase(closingMarks.begin());
        closingMarks.push_back(open->second);
    }
}

void Session::refresh() {
    static const Counts empty;
    selected=0;
    if(auto it=symbols.find(raw);it!=symbols.end()) {
        choices.clear();
        for(const auto &text:it->second) choices.push_back({text,1,Kind::Punctuation,"",raw});
        // The same quote key can both open and close. Keep half-width at 2.
        if(!closingMarks.empty() && (raw=="'" || raw=="\"" || raw==">" || raw=="<")) {
            auto close=find_if(choices.begin(),choices.end(),[&](const Choice &c){
                return c.text==closingMarks.back();
            });
            if(close!=choices.end() && ((raw==">" || raw=="<") ? (close->text=="》" || close->text=="〉") :
               (close->text=="」" || close->text=="』" || close->text=="’" || close->text=="”")))
                iter_swap(choices.begin(),close);
        }
        return;
    }
    choices=dict.suggest(raw,learning?counts:empty,correction,mixed,missing,extensions,
                         learnPhrases?&phrases:nullptr);
}
void Session::breakSequence() {
    previous={}; run={}; withinComposition=false;
}
void Session::reset() {
    raw.clear(); choices.clear(); selected=0; recent.clear(); breakSequence();
}
void Session::clearTrials() {
    trials.clear(); recent.clear(); breakSequence();
}
void Session::forgetPhrase(const string &id) {
    phrases.erase(id);
    trials.erase(remove(trials.begin(),trials.end(),id),trials.end());
    recent.clear(); breakSequence();
}
// A backspace immediately after committing a selection also retracts its
// contribution to phrase learning. The client still handles the deletion.
bool Session::undoSelection() {
    bool changed=false;
    for(const auto &[id,uses]:recent) {
        if(!uses) {
            trials.erase(remove(trials.begin(),trials.end(),id),trials.end());
            continue;
        }
        auto it=phrases.find(id);
        if(it==phrases.end() || it->second.uses!=uses+1) continue;
        if(uses==1) {
            phrases.erase(it);
            if(trials.size()<maxTrials) trials.push_back(id);
        } else it->second.uses=uses;
        changed=true;
    }
    recent.clear();
    return changed;
}
bool Session::learnSelection(const Choice &c,bool remaining) {
    if(!learnPhrases || (c.kind!=Kind::Match && c.kind!=Kind::Personal) ||
       !c.cuts || c.chars>6) {
        breakSequence(); return false;
    }
    using Clock=std::chrono::steady_clock;
    auto now=Clock::now();
    // Across separate compositions only combine two adjacent, individually
    // chosen characters. Across a longer run also learn its final pair.
    if(!withinComposition && (remaining || c.chars!=1 || countBits(previous.cuts)!=1 ||
        now-lastSelection>std::chrono::seconds(12))) breakSequence();
    lastSelection=now;
    bool changed=false;
    auto remember=[&](const Phrase &p) {
        if(p.code.size()>12 || countBits(p.cuts)>6 || p.text.empty()) return;
        const string id=p.code+"|"+p.text;
        auto old=phrases.find(id);
        if(old!=phrases.end() && old->second.uses>=2) {
            if(old->second.uses<10000) {
                recent.emplace_back(id,old->second.uses++);
                changed=true;
            }
            return;
        }
        if(!dict.validPhrase(p) || phrases.size()>=maxPhrases) return;
        auto trial=find(trials.begin(),trials.end(),id);
        if(trial==trials.end()) {
            if(trials.size()>=maxTrials) trials.erase(trials.begin());
            trials.push_back(id);
            recent.emplace_back(id,0);
            return;
        }
        trials.erase(trial);
        recent.emplace_back(id,1);
        Phrase confirmed=p;
        confirmed.uses=2;
        phrases[id]=confirmed; changed=true;
    };
    Phrase selectedWord{c.code,c.text,c.cuts,1};
    if(c.kind==Kind::Personal && phrases.count(c.learnKey)) remember(selectedWord);
    auto join=[&](const Phrase &a) {
        if(a.code.size()+c.code.size()>12 || countBits(a.cuts)+c.chars>6) return Phrase{};
        return Phrase{a.code+c.code,a.text+c.text,a.cuts|(c.cuts<<a.code.size()),1};
    };
    bool hadPrevious=!previous.text.empty();
    if(hadPrevious) {
        Phrase pair=join(previous);
        remember(pair);
        run=join(run);
        if(!remaining && run.code!=pair.code) remember(run);
    } else run=selectedWord;
    previous=selectedWord;
    withinComposition=remaining;
    if(!remaining && (hadPrevious || c.chars!=1)) breakSequence();
    return changed;
}
Result Session::choose(size_t index) {
    if(index>=choices.size()) return {};
    recent.clear();
    const auto choice=choices[index];
    Result result;
    result.insert=choice.text;
    if(choice.kind==Kind::Punctuation) {
        acceptMark(choice.text); reset(); return result;
    }
    if(learning && choice.kind!=Kind::Personal && !choice.learnKey.empty()) {
        result.learn=choice.learnKey;
        unsigned &old=counts[result.learn];
        old=min(10000u,old+1);
    }
    result.phrasesChanged=learnSelection(choice,choice.used<raw.size());
    raw.erase(0,choice.used);
    if(raw.empty()) { choices.clear(); selected=0; } else refresh();
    return result;
}
Result Session::finish() {
    Result result;
    breakSequence();
    if(raw.empty()) { result.handled=false; return result; }
    if(punctuating()) return choose(selected);
    if(selected<choices.size()) {
        const auto &c=choices[selected];
        result.insert=c.text+raw.substr(c.used);
    } else result.insert=raw;
    reset();
    return result;
}
Result Session::key(const string &key) {
    Result out;
    if(key=="delete" && raw.empty()) out.phrasesChanged=undoSelection();
    recent.clear();
    if(punctuating()) {
        if(key=="esc" || key=="delete") { reset(); out.cancelled=true; return out; }
        if(key=="0" || key=="raw") { out.insert=raw; reset(); return out; }
        if(key=="return" || key==" ") return choose(selected);
        if(key.size()==1 && key[0]>='1' && key[0]<='9' && size_t(key[0]-'1')<choices.size())
            return choose(key[0]-'1');
        if(key=="left" || key=="right" || key=="previous" || key=="next") {
            bool back=key=="left" || key=="previous";
            selected=(selected+(back?choices.size()-1:1))%choices.size();
            return out;
        }
        // Commit the highlighted symbol and process the very same keystroke
        // as the start of the next composition, including another symbol.
        string mark=choose(selected).insert;
        out=this->key(key);
        if(!out.handled && key.size()==1) { out.handled=true; out.insert=key; }
        out.insert=mark+out.insert;
        return out;
    }
    if(key=="`") {
        breakSequence();
        if (!raw.empty()) out=finish();
        latin=!latin;
        return out;
    }
    if(latin) {
        if(key=="esc") { latin=false; return out; }
        out.handled=false; return out;
    }
    if(key.size()==1 && (letter(key[0]) || (key=="'"&&!raw.empty()&&raw.back()!='\''))) {
        if(raw.size()>=limit) { out.insert=raw; reset(); }
        raw+=key;
        refresh();
        return out;
    }
    if(symbols.count(key)) {
        breakSequence();
        // Resolve every unconsumed prefix. A recognised English ending keeps
        // ASCII punctuation so that "Mac." and "hello!" keep working.
        bool chinese=true;
        while(!raw.empty()) {
            if(choices.empty()) { out.insert+=raw; reset(); chinese=false; break; }
            const Choice c=choices[selected];
            out.insert+=c.text;
            chinese=!c.text.empty() && static_cast<unsigned char>(c.text.back())>=128;
            raw.erase(0,c.used);
            refresh();
        }
        if(chinese) { raw=key; refresh(); }
        else out.insert+=key;
        return out;
    }
    if(raw.empty()) { breakSequence(); out.handled=false; return out; }
    if(key=="esc") { reset(); out.cancelled=true; return out; }
    if(key=="delete") { raw.pop_back(); refresh(); out.cancelled=raw.empty(); if(raw.empty()) breakSequence(); return out; }
    if(key=="raw"||key=="0") { out.insert=raw; reset(); return out; }
    if(key=="return") return choose(selected);
    if(key.size()==1 && key[0]>='1' && key[0]<='9') {
        size_t index=page()*pageSize+key[0]-'1';
        if(index>=choices.size() && choices.size()==1 && choices.front().kind==Kind::Literal) {
            out.insert=raw+key; reset(); return out;
        }
        return choose(index);
    }
    if(key==" " && spaceSelectsFirst) return choose(page()*pageSize);
    if(key==" " && choices.size()==1 && choices[0].kind==Kind::Literal) {
        out.insert=raw+" "; reset(); return out;
    }
    if(key==" "||key=="next"||key=="previous") {
        if(pages()) selected=((page()+(key=="previous"?pages()-1:1))%pages())*pageSize;
        return out;
    }
    if(key=="left"||key=="right") {
        if(!choices.empty()) selected=(selected+(key=="left"?choices.size()-1:1))%choices.size();
        return out;
    }
    out.handled=false;
    return out;
}
}
