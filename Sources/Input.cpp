// SPDX-License-Identifier: AGPL-3.0-only
#include "Input.hpp"

namespace ast {
Tables::Tables(const string& dir) {
    for (const string name : {"romanji-hiragana.tsv","kotoeri.tsv"}) {
        std::ifstream in(dir+"/"+name);
        if (!in) throw std::runtime_error("Missing "+name);
        for (string s; std::getline(in,s);) {
            if (!s.empty() && s.back()=='\r') s.pop_back();
            if (s.empty() || s.front()=='#') continue;
            auto a=s.find('\t'), b=s.find('\t',a+1);
            if (a==string::npos) throw std::runtime_error("Invalid "+name);
            string first=s.substr(0,a), second=s.substr(a+1,b-a-1);
            string third=b==string::npos ? "" : s.substr(b+1);
            if (name=="kotoeri.tsv") { kotoeri[first+"\t"+second]=third; continue; }
            if (third.size()>=first.size() || first.substr(first.size()-third.size())!=third)
                throw std::runtime_error("Invalid romaji carry");
            rules[first]={unicode(second),third.size()};
            for(size_t n=1;n<first.size();++n) prefixes.insert(first.substr(0,n));
        }
    }
    for (auto& r : std::map<string,Text>{{"/",U"・"},{"!",U"！"},{"?",U"？"},{"(",U"（"},{")",U"）"}})
        rules[r.first]={r.second,0};
}
vector<Tables::Unit> Tables::parse(const string& raw,bool finish) const {
    vector<Unit> out;
    for (size_t i=0;i<raw.size();) {
        string part;
        const Rule* best=nullptr;
        size_t len=0;
        for(size_t j=i;j<raw.size();++j) {
            // Capitalized text can be mixed into a kana sentence as literal Latin.
            if (raw[j]>='A' && raw[j]<='Z') break;
            part+=raw[j];
            auto hit=rules.find(part);
            if(hit!=rules.end()) { best=&hit->second; len=part.size()-best->carry; }
            if (!prefixes.count(part)) break;
            if (!finish && j+1==raw.size()) best=nullptr;
        }
        if (len==2 && raw.compare(i,2,"nn")==0 && i+2<raw.size()
            && string("aiueoy").find(raw[i+2])!=string::npos) len=1;
        if (best) {
            out.push_back({i,i+len,best->output});
            i+=len;
        } else {
            out.push_back({i,i+1,Text(1,static_cast<unsigned char>(raw[i]))});
            ++i;
        }
    }
    return out;
}
string Tables::command(const string& key,bool conv,bool useKotoeri) const {
    if (useKotoeri) {
        auto f=kotoeri.find((conv ? "Conversion\t" : "Composition\t")+key);
        if(f!=kotoeri.end() && f->second!="ReportBug") return f->second;
        if (conv && (key=="Ctrl v" || key=="Ctrl r")) return key=="Ctrl v"?"ConvertNextPage":"ConvertPrevPage";
    }
    static const std::map<string,string> common={
        {"Enter","Commit"},{"ESC","Cancel"},{"Space","Convert"},{"Tab","PredictAndConvert"},
        {"F6","DisplayAsHiragana"},{"F7","DisplayAsFullKatakana"},{"F8","DisplayAsHalfWidth"},
        {"F9","DisplayAsFullAlphanumeric"},{"F10","DisplayAsHalfAlphanumeric"},
        {"Backspace","Backspace"},{"Delete","Delete"},{"Left","MoveCursorLeft"},{"Right","MoveCursorRight"},
        {"Home","MoveCursorToBeginning"},{"End","MoveCursorToEnd"},{"F2","ConvertWithoutHistory"}
    };
    static const std::map<string,string> conversion={
        {"Left","SegmentFocusLeft"},{"Right","SegmentFocusRight"},{"Home","SegmentFocusFirst"},
        {"End","SegmentFocusLast"},{"Backspace","Cancel"},{"Delete","Cancel"},{"Shift Left","SegmentWidthShrink"},
        {"Shift Right","SegmentWidthExpand"},{"Space","ConvertNext"},{"Shift Space","ConvertPrev"},
        {"Down","ConvertNext"},{"Up","ConvertPrev"},{"Tab","ConvertNext"},{"Shift Tab","ConvertPrev"},
        {"PageDown","ConvertNextPage"},{"PageUp","ConvertPrevPage"},
        {"Shift Down","ConvertNextPage"},{"Shift Up","ConvertPrevPage"}
    };
    if(conv && conversion.count(key)) return conversion.at(key);
    if(!conv && key=="Down") return "Convert";
    return common.count(key)?common.at(key):"";
}
// Use only existing candidates that differ in one homophone. Keep the
// original sentence, segmentation and alternatives if the cues conflict.
void preferContextVariant(const Query& q,Results& rows) {
    if(!q.ai || rows.size()<2) return;
    const auto at=q.reading.find(U"かいとう");
    if(at==Text::npos || q.reading.find(U"かいとう",at+4)!=Text::npos) return;
    const Text top=joined(rows.front());
    auto word=top.find(U"回答");
    if(word==Text::npos) word=top.find(U"解答");
    if(word==Text::npos) return;
    // Bound the topic to the current and immediately preceding sentence.
    Text context=q.left+top.substr(0,word);
    const auto last=context.find_last_of(U"。！？!?\n");
    if(last!=Text::npos && last>0) {
        const auto prior=context.find_last_of(U"。！？!?\n",last-1);
        if(prior!=Text::npos) context.erase(0,prior+1);
    }
    auto matches=[&](std::initializer_list<const char32_t*> cues) {
        for(auto cue:cues) if(context.find(cue)!=Text::npos) return true;
        return false;
    };
    if(!matches({U"冷凍",U"凍らせ",U"凍った",U"圧縮ファイル",U"圧縮した",U"圧縮フォルダ",
                 U"ZIPファイル",U"zipファイル",U"アーカイブファイル"})) return;
    if(matches({U"質問",U"問い合わせ",U"問合せ",U"アンケート",U"返答",U"照会",U"設問",
                U"試験",U"問題",U"回答",U"解答",U"返信",U"クイズ"})) return;
    const Text wanted=top.substr(0,word)+U"解凍"+top.substr(word+2);
    auto it=std::find_if(rows.begin()+1,rows.end(),[&](const Sentence& s){ return joined(s)==wanted; });
    if(it!=rows.end()) std::rotate(rows.begin(),it,it+1);
}

void Session::revert() {
    focus=walkIndex=0; segments.clear(); walk.clear(); walking=false;
}
void Session::reset() {
    revert(); raw.clear(); keys.clear(); cursor=0; left.clear(); following.clear();
    disableMultiType();
}
void Session::disableMultiType() {
    // The segment boundaries were measured against the mixed reading and
    // cannot be reused for the plain romaji reading after a mode switch.
    if(multiType && converting()) revert();
    multiType=nullptr;
    japaneseSeen=lettersShown=mixed=false;
    preeditUnits.clear(); finishedUnits.clear();
}
void Session::updateLanguages() {
    if(!multiType) return;
    if(raw.empty()) { disableMultiType(); return; }
    auto typing=multiType->split(raw,left,false);
    auto finished=multiType->split(raw,left,true);
    auto unitsFor=[&](const vector<LanguageDetector::Piece>& parts,bool finish) {
        vector<Tables::Unit> result;
        size_t start=0;
        for(auto piece:parts) {
            if(piece.end<=start || piece.end>raw.size()) return tables.parse(raw,finish);
            if(piece.english) {
                for(size_t i=start;i<piece.end;++i)
                    result.push_back({i,i+1,Text(1,static_cast<unsigned char>(raw[i]))});
            } else {
                // A language boundary also finishes a preceding lone n.
                auto span=tables.parse(raw.substr(start,piece.end-start),finish || piece.end<raw.size());
                for(auto& u:span) result.push_back({start+u.begin,start+u.end,std::move(u.text)});
            }
            start=piece.end;
        }
        if(start!=raw.size()) return tables.parse(raw,finish);
        return result;
    };
    // Empty split means no English span. Keep short ambiguous prefixes in
    // Latin until Japanese is established, including after a Backspace.
    if(typing.empty()) {
        if(!lettersFirst || japaneseSeen || multiType->japanese(raw,left)) japaneseSeen=true;
        else typing.push_back({raw.size(),true});
    } else if(std::any_of(typing.begin(),typing.end(),[](auto p){return !p.english;})) {
        japaneseSeen=true;
    }
    lettersShown=typing.size()==1 && typing.front().english && typing.front().end==raw.size();
    mixed=finished.size()>1;
    preeditUnits=unitsFor(typing,false);
    finishedUnits=unitsFor(finished,true);
}
vector<Tables::Unit> Session::units(bool finish) const {
    if(!multiType) return tables.parse(raw,finish);
    return finish?finishedUnits:preeditUnits;
}
bool Session::englishSpace() const {
    return multiType && !converting() && !empty() && cursor==raw.size() &&
           multiType->spaceEndsWord(raw,left);
}
Text Session::commitText() const {
    // Return confirms ambiguous Latin text as displayed. Space can still
    // resolve a Japanese reading for the very same keys.
    return multiType && lettersShown && !converting()?unicode(raw):reading();
}
Query Session::query(bool ai,int preset) const {
    Query q{reading(),left,following,keys,ai,preset};
    if(multiType && ai && mixed && raw.find_first_of("ABCDEFGHIJKLMNOPQRSTUVWXYZ")==string::npos) {
        // For lowercase mixed input the upstream AI uses the raw keystrokes
        // and normal kana reading to distinguish a word from a typing error.
        q.reading.clear();
        for(const auto& u:tables.parse(raw,true)) q.reading+=u.text;
    }
    return q;
}
bool Session::insert(char c,uint64_t ms) {
    if(converting() || c<32 || c>126 || raw.size()>=512) return false;
    raw.insert(cursor,1,c);
    keys.insert(keys.begin()+cursor,{c,ms}); ++cursor;
    updateLanguages();
    return true;
}
void Session::edit(const string& cmd) {
    if(converting()) { revert(); return; }
    if(cmd=="Cancel") { reset(); return; }
    if(cmd=="MoveCursorToBeginning") { cursor=0; return; }
    if(cmd=="MoveCursorToEnd") { cursor=raw.size(); return; }
    size_t prev=0,next=raw.size();
    for(auto& u : units(false)) {
        if(u.begin<cursor) prev=u.begin;
        if(u.end>cursor) { next=u.end; break; }
    }
    if(cmd=="MoveCursorLeft") cursor=prev;
    if(cmd=="MoveCursorRight") cursor=next;
    if(cmd=="Backspace" || cmd=="Delete") {
        size_t a=cmd=="Backspace" ? prev:cursor, b=cmd=="Backspace" ? cursor:next;
        raw.erase(a,b-a); keys.erase(keys.begin()+a,keys.begin()+b); cursor=a;
        updateLanguages();
    }
}
Text Session::reading(bool finish) const {
    Text text;
    for(auto& u : units(finish)) text+=u.text;
    return text;
}
Text Session::display() const {
    if (!converting()) return reading(false);
    Text t;
    for(auto& s:segments) t+=s.value();
    return t;
}
size_t Session::caret() const {
    size_t n=0;
    if (converting()) {
        for(size_t i=0;i<focus;++i) n+=segments[i].value().size();
    } else {
        for(auto& u:units(false)) if(u.end<=cursor) n+=u.text.size();
    }
    return n;
}
string Session::original(size_t start,size_t length) const {
    size_t pos=0;
    string result;
    for(auto& u:units(true)) {
        if(pos>=start && pos<start+length) result+=raw.substr(u.begin,u.end-u.begin);
        pos+=u.text.size();
    }
    return result;
}
// Only accept alternative spans aligned on both reading boundaries.
static Text aligned(const Sentence& row,size_t a,size_t b) {
    size_t p=0;
    Text result;
    for(const auto& part:row) {
        if(!part.length || part.value.empty()) return {};
        if(p>=a) result+=part.value;
        else if(p+part.length>a) return {};
        p+=part.length;
        if(p==b) return result;
        if(p>b) return {};
    }
    return {};
}
void Session::enrich(const Results& rows,size_t which) {
    auto& s=segments.at(which);
    for(auto& row:rows) append(s.choices,joined(row));
}
void Session::addForms(size_t which) {
    auto& s=segments.at(which);
    append(s.choices,s.reading); append(s.choices,kata(s.reading));
    append(s.choices,unicode(original(s.start,s.reading.size())));
}
void Session::convert(const Results& rows,bool smart) {
    revert();
    Text t=reading();
    if(t.empty()) return;
    Sentence top;
    if(!rows.empty()) top=rows[0];
    size_t len=0;
    for(const auto& p:top) {
        if(p.length==0 || p.value.empty() || p.length>t.size()-len) {len=0;break;}
        len+=p.length;
    }
    if(len!=t.size()) top={{t.size(),top.empty() || joined(top).empty()?t:joined(top)}};
    size_t pos=0;
    for(const auto& part:top) {
        segments.push_back({t.substr(pos,part.length),part.value,pos,0,{part.value}});
        pos+=part.length;
    }
    for(const auto& row:rows) {
        // A corrected spelling or a mixed Latin/kana reading can have more
        // or fewer units than the preedit. An internal boundary at the old
        // length must not turn a whole-sentence candidate into a prefix.
        size_t span=0;
        bool compatible=true;
        for(const auto& part:row) {
            if(!part.length || part.value.empty() || part.length>t.size()-span) {
                compatible=false; break;
            }
            span+=part.length;
        }
        if(!compatible || span!=t.size()) {
            if(segments.size()==1) append(segments.front().choices,joined(row));
            continue;
        }
        for(size_t i=0;i<segments.size();++i) {
            auto& s=segments[i];
            auto n=s.choices.size();
            append(s.choices,aligned(row,s.start,s.start+s.reading.size()));
            if(s.choices.size()!=n) walk.emplace_back(i,n);
        }
    }
    walking=smart && segments.size()>1 && !walk.empty();
    if(walking) focus=walk.front().first;
    for(size_t i=0;i<segments.size();++i) addForms(i);
}
void Session::format(const string& cmd) {
    if (empty()) return;
    if (!converting()) convert({},false);
    auto& s=segments[focus];
    Text text=s.reading;
    if(cmd=="DisplayAsFullKatakana") text=kata(text);
    if(cmd=="DisplayAsHalfWidth") text=halfKana(text);
    if(cmd=="DisplayAsFullAlphanumeric" || cmd=="DisplayAsHalfAlphanumeric") {
        text=unicode(original(s.start,s.reading.size()));
        if(text.empty()) text=s.reading;
        if(cmd=="DisplayAsFullAlphanumeric") text=full(text);
    }
    walking=false;
    append(s.choices,text); s.index=std::find(s.choices.begin(),s.choices.end(),text)-s.choices.begin();
}
void Session::choose(size_t index) {
    if(converting() && index<segments[focus].choices.size()) {
        walking=false; segments[focus].index=index;
    }
}
void Session::select(const string& cmd) {
    if(!converting()) return;
    if(cmd=="ConvertNext" && walking && walkIndex<walk.size()) {
        auto [target,index]=walk[walkIndex++];
        for(auto& s:segments) s.index=0;
        focus=target; segments[focus].index=index;
        return;
    }
    walking=false;
    if(cmd=="SegmentFocusLeft" && focus>0) --focus;
    if(cmd=="SegmentFocusRight" && focus+1<segments.size()) ++focus;
    if(cmd=="SegmentFocusFirst") focus=0;
    if(cmd=="SegmentFocusLast") focus=segments.size()-1;
    auto& s=segments[focus];
    const size_t n=s.choices.size();
    if(cmd=="ConvertNext" || cmd=="PredictAndConvert" || cmd=="Convert") s.index=(s.index+1)%n;
    if(cmd=="ConvertPrev") s.index=(s.index+n-1)%n;
    if(cmd=="ConvertNextPage") s.index=s.index/8*8+8<n?s.index/8*8+8:0;
    if(cmd=="ConvertPrevPage") s.index=s.index<8?(n-1)/8*8:s.index/8*8-8;
}
void Session::resize(int delta) {
    if(!converting()) return;
    auto text=reading();
    size_t a=segments[focus].start,b=a+segments[focus].reading.size();
    if((delta<0 && b<=a+1) || (delta>0 && b>=text.size())) return;
    // Do not split a romaji syllable, e.g. kyo or sha.
    size_t pos=0,prev=a,next=text.size();
    for(auto& u:units(true)) {
        pos+=u.text.size();
        if(pos<b && pos>a) prev=pos;
        if(pos>b) {next=pos; break;}
    }
    b=delta<0 ? prev:next;
    if(b<=a) return;
    walking=false;
    size_t after=std::min(segments.size(),focus+2);
    while(after<segments.size() && segments[after].start<b) ++after;
    size_t end=after==segments.size()?text.size():segments[after].start;
    segments.erase(segments.begin()+focus,segments.begin()+after);
    auto add=[&](size_t i,size_t begin,size_t stop){
        auto r=text.substr(begin,stop-begin);
        segments.insert(segments.begin()+i,Segment{r,r,begin,0,{r}});
        addForms(i);
    };
    add(focus,a,b);
    if(end>b) add(focus+1,b,end);
}
} // namespace ast
