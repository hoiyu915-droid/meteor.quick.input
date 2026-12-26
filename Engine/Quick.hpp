#pragma once
#include <algorithm>
#include <cstdint>
#include <chrono>
#include <map>
#include <memory>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace quick {
using std::string;
using Counts = std::unordered_map<string, unsigned>;
enum class Kind { Match, Corrected, Missing, Extension, Combined, Literal, Personal, Punctuation };

struct Phrase {
    string code, text;
    uint32_t cuts = 0;
    unsigned uses = 0;
};
using PhraseBook = std::map<string,Phrase>;
// First occurrences live only in memory, separately from learned vocabulary.
using PhraseTrials = std::vector<string>;

struct Choice {
    string text;
    size_t used = 0;       // source bytes, including separators
    Kind kind = Kind::Match;
    string learnKey;       // a dictionary entry, never the uncommitted input
    string code;           // actual code, for showing adjacent-key corrections
    double score = 0;
    int chars = 0;
    uint32_t cuts = 0;
};

class Dictionary {
    struct Entry {
        string text;
        uint32_t cuts;
        int score;
    };
    std::unordered_map<string, std::vector<Entry>> table;
    std::vector<string> orderedCodes;
    std::unordered_set<string> english;
    std::unordered_set<string> systemEnglish;
public:
    Dictionary(const string &lexicon, const string &englishPath);
    std::vector<Choice> suggest(const string &input, const Counts &counts,
                                bool corrections=true, bool mixed=true,
                                bool missing=true, bool extensions=true,
                                const PhraseBook *personal=nullptr) const;
    bool validPhrase(const Phrase &phrase) const;
    size_t size() const { return table.size(); }
};

struct Result {
    bool handled = true;
    string insert;
    string learn;
    bool cancelled = false;
    bool phrasesChanged = false;
};

class Session {
    PhraseBook temporary;
    PhraseTrials temporaryTrials;
    std::vector<std::pair<string,unsigned>> recent;
    std::vector<string> closingMarks;
    Phrase previous, run;
    bool withinComposition = false;
    std::chrono::steady_clock::time_point lastSelection;
    bool learnSelection(const Choice &choice, bool remaining);
    bool undoSelection();
    void acceptMark(const string &text);
public:
    static constexpr size_t pageSize = 9, limit = 96, maxPhrases=2048, maxTrials=512;
    const Dictionary &dict;
    Counts &counts;
    PhraseBook &phrases;
    PhraseTrials &trials;
    bool correction = true, mixed = true, learning = true, latin = false, spaceSelectsFirst = false;
    bool missing = true, extensions = true, learnPhrases = true;
    string raw;
    std::vector<Choice> choices;
    size_t selected = 0;
    Session(const Dictionary &d, Counts &c, PhraseBook *book=nullptr,PhraseTrials *pending=nullptr)
        :dict(d),counts(c),phrases(book?*book:temporary),trials(pending?*pending:temporaryTrials) {}
    Session(const Session &)=delete;
    Session &operator=(const Session &)=delete;
    void refresh();
    void reset();
    void breakSequence();
    void clearTrials();
    void forgetPhrase(const string &id);
    bool punctuating() const { return !choices.empty() && choices.front().kind==Kind::Punctuation; }
    const string &marked() const { return punctuating()?choices[selected].text:raw; }
    size_t page() const { return selected/pageSize; }
    size_t pages() const { return (choices.size()+pageSize-1)/pageSize; }
    Result choose(size_t index);
    Result key(const string &key);
    Result finish();
};
string roots(const string &input);
}
