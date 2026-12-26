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
enum class Kind { Match, Corrected, Missing, Extension, Combined, Literal, Personal };

struct Phrase {
    string code, text;
    uint32_t cuts = 0;
    unsigned uses = 0;
};
using PhraseBook = std::map<string,Phrase>;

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
    Phrase previous, run;
    bool withinComposition = false;
    std::chrono::steady_clock::time_point lastSelection;
    bool learnSelection(const Choice &choice, bool remaining);
public:
    static constexpr size_t pageSize = 9, limit = 96, maxPhrases=2048;
    const Dictionary &dict;
    Counts &counts;
    PhraseBook &phrases;
    bool correction = true, mixed = true, learning = true, latin = false, spaceSelectsFirst = false;
    bool missing = true, extensions = true, learnPhrases = true;
    string raw;
    std::vector<Choice> choices;
    size_t selected = 0;
    Session(const Dictionary &d, Counts &c, PhraseBook *book=nullptr)
        :dict(d),counts(c),phrases(book?*book:temporary) {}
    Session(const Session &)=delete;
    Session &operator=(const Session &)=delete;
    void refresh();
    void reset();
    void breakSequence();
    size_t page() const { return selected/pageSize; }
    size_t pages() const { return (choices.size()+pageSize-1)/pageSize; }
    Result choose(size_t index);
    Result key(const string &key);
    Result finish();
};
string roots(const string &input);
}
