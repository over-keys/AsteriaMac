// SPDX-License-Identifier: AGPL-3.0-only
#pragma once
#include <algorithm>
#include <chrono>
#include <codecvt>
#include <cstdint>
#include <fstream>
#include <locale>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

namespace ast {
using Text = std::u32string;
using std::string;
using std::vector;
inline Text unicode(const string& s) {
    return std::wstring_convert<std::codecvt_utf8<char32_t>,char32_t>().from_bytes(s);
}
inline string utf8(const Text& s) {
    return std::wstring_convert<std::codecvt_utf8<char32_t>,char32_t>().to_bytes(s);
}
inline char lower(char c) { return c >= 'A' && c <= 'Z' ? c + 32 : c; }
inline Text kata(Text t) {
    for (auto& c : t) if (c >= U'ぁ' && c <= U'ゖ') c += 96;
    return t;
}
inline Text full(Text t) {
    for (auto& c : t) if (c >= 33 && c <= 126) c += 0xfee0;
    return t;
}
inline Text halfKana(const Text& t) {
    static const Text wide = U"。「」、・ヲァィゥェォャュョッーアイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワン゛゜";
    static const Text voiced = U"ガギグゲゴザジズゼゾダヂヅデドバビブベボヴパピプペポ";
    static const Text plain = U"カキクケコサシスセソタチツテトハヒフヘホウハヒフヘホ";
    Text r;
    for (auto c : kata(t)) {
        auto v = voiced.find(c);
        if (v != Text::npos) c = plain[v];
        auto p = wide.find(c);
        r += p == Text::npos ? c : char32_t(0xff61 + p);
        if (v != Text::npos) r += v < 21 ? U'ﾞ' : U'ﾟ';
    }
    return r;
}
struct Stroke {
    char key;
    uint64_t time;
};
struct Query {
    Text reading, left, following;
    vector<Stroke> keys;
    bool ai = true;
    int preset = 6;
};
struct Part {
    size_t length;
    Text value;
};
using Sentence = vector<Part>;
using Results = vector<Sentence>;
inline Text joined(const Sentence& s) {
    Text out;
    for (const auto& part : s) out += part.value;
    return out;
}
void preferContextVariant(const Query& query,Results& rows);
inline void append(vector<Text>& list, const Text& t) {
    if (!t.empty() && std::find(list.begin(),list.end(),t)==list.end()) list.push_back(t);
}
struct Tables {
    struct Rule { Text output; size_t carry; };
    std::map<string,Rule> rules;
    std::set<string> prefixes;
    std::map<string,string> kotoeri;
    explicit Tables(const string& dir);
    // Each element is a single editing unit, including the associated original keys.
    struct Unit { size_t begin, end; Text text; };
    vector<Unit> parse(const string& raw, bool finish) const;
    string command(const string& key, bool converting, bool useKotoeri) const;
};
struct Segment {
    Text reading, first;
    size_t start = 0, index = 0;
    vector<Text> choices;
    const Text& value() const { return choices.at(index); }
};
// The production detector uses Asteria's switchless dictionary. The input
// core can also be built and tested without loading the Rust runtime.
struct LanguageDetector {
    struct Piece { size_t end; bool english; };
    virtual ~LanguageDetector()=default;
    virtual vector<Piece> split(const string&,const Text&,bool finished) const=0;
    virtual bool japanese(const string&,const Text&) const=0;
    virtual bool spaceEndsWord(const string&,const Text&) const=0;
};
struct Session {
    const Tables& tables;
    explicit Session(const Tables& t) : tables(t) {}
    string raw;
    vector<Stroke> keys;
    size_t cursor = 0, focus = 0;
    vector<Segment> segments;
    Text left, following;
    // Set before the first key. The detector must outlive the composition.
    const LanguageDetector* multiType=nullptr;
    bool lettersFirst=true;
    bool walking = false;
    vector<std::pair<size_t,size_t>> walk;
    size_t walkIndex = 0;
    bool empty() const { return raw.empty(); }
    bool converting() const { return !segments.empty(); }
    bool insert(char c, uint64_t ms);
    void edit(const string& cmd);
    Text reading(bool finish = true) const;
    Text display() const;
    size_t caret() const;
    string original(size_t start, size_t length) const;
    Query query(bool ai, int preset) const;
    Text commitText() const;
    bool englishSpace() const;
    void disableMultiType();
    void reset();
    void revert();
    void convert(const Results& rows, bool smart);
    void format(const string& cmd);
    void select(const string& cmd);
    void choose(size_t index);
    void resize(int delta);
    void enrich(const Results& rows, size_t which);
    void addForms(size_t which);
private:
    bool japaneseSeen=false, lettersShown=false, mixed=false;
    vector<Tables::Unit> preeditUnits, finishedUnits;
    void updateLanguages();
    vector<Tables::Unit> units(bool finish) const;
};
} // namespace ast
