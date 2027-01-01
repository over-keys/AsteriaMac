#include "Input.hpp"
#include "Tab.hpp"
#include <iostream>
#include <random>
using namespace ast;

class TestLanguages final : public LanguageDetector {
public:
    vector<Piece> split(const string& raw,const Text&,bool) const override {
        if(raw=="kyouhagoogledes") return {{6,false},{12,true},{15,false}};
        if(raw=="iPhonewotsukau") return {{6,true},{14,false}};
        if(raw=="think") return {{5,true}};
        if(raw=="broken") return {{5,true},{2,false}};
        return {};
    }
    bool japanese(const string& raw,const Text& left) const override {
        return !left.empty() || raw.size()>=5;
    }
    bool spaceEndsWord(const string& raw,const Text& left) const override {
        return left.empty() && (raw=="think" || raw=="i");
    }
};
static unsigned n=0;
#define CHECK(x) do { if (!(x)) {std::cerr<<__FILE__<<":"<<__LINE__<<" "<<#x<<std::endl;return 1;} ++n; } while(0)
int main(){
    Tables t("Resources");
    Session s(t);
    auto type=[&](string text) {
        s.reset();
        for(char c:text) s.insert(c,s.keys.size()*70);
    };
    for(auto& item:std::map<string,Text>{
        {"katteirunekogasaikinnfutottekita.",U"かっているねこがさいきんふとってきた。"},
        {"nihongo",U"にほんご"},{"konnnichiha",U"こんにちは"},{"konnichiha",U"こんにちは"},
        {"kan'i",U"かんい"},{"shashin",U"しゃしん"},{"gakkou",U"がっこう"},
        {"ryokou",U"りょこう"},{"matcha",U"まっちゃ"},{"fa-ru",U"ふぁーる"},
        {"12/24",U"12・24"},{"n",U"ん"},{"xtsu",U"っ"},{"pa-thi-",U"ぱーてぃー"},
        {"RNA",U"RNA"},{"[aiueo]",U"「あいうえお」"}}) {
        type(item.first);
        if(s.reading()!=item.second)std::cerr<<item.first<<" -> "<<utf8(s.reading())<<std::endl;
        CHECK(s.reading()==item.second);
        CHECK(s.original(0,s.reading().size())==item.first);
    }
    type("shashin");
    CHECK(s.display()==U"しゃしn"); CHECK(s.caret()==4);
    s.edit("Backspace"); CHECK(s.display()==U"しゃし");
    s.edit("MoveCursorLeft"); CHECK(s.caret()==2);
    s.edit("Backspace"); CHECK(s.display()==U"し");
    s.edit("Delete"); CHECK(s.keys.empty() && s.empty());
    CHECK(halfKana(U"がっこう、ぱぴぷぺぽゔ。")==U"ｶﾞｯｺｳ､ﾊﾟﾋﾟﾌﾟﾍﾟﾎﾟｳﾞ｡");
    CHECK(unicode(utf8(U"𠮷田🙂"))==U"𠮷田🙂");
    CHECK(t.command("Ctrl j",false,false).empty());
    CHECK(t.command("Ctrl j",false,true)=="DisplayAsHiragana");
    CHECK(t.command("Ctrl k",false,true)=="DisplayAsFullKatakana");
    CHECK(t.command("Ctrl l",true,true)=="DisplayAsFullAlphanumeric");
    CHECK(t.command("Ctrl ;",false,true)=="DisplayAsHalfWidth");
    CHECK(t.command("Ctrl :",true,true)=="DisplayAsHalfAlphanumeric");
    CHECK(t.command("Ctrl b",true,true)=="SegmentFocusLeft");
    CHECK(t.command("Ctrl b",false,true)=="MoveCursorLeft");
    CHECK(t.command("Ctrl n",true,true)=="ConvertNext");
    CHECK(t.command("Ctrl p",true,true)=="ConvertPrev");
    CHECK(t.command("Ctrl i",true,true)=="SegmentWidthShrink");
    CHECK(t.command("Ctrl o",true,true)=="SegmentWidthExpand");
    CHECK(t.command("Option x",false,true)=="DisplayAsFullKatakana");
    CHECK(t.command("Ctrl m",false,true)=="Commit");
    CHECK(t.command("Shift Right",true,false)=="SegmentWidthExpand");
    CHECK(t.command("F7",true,false)=="DisplayAsFullKatakana");
    type("nihongo"); s.format("DisplayAsFullKatakana"); CHECK(s.display()==U"ニホンゴ");
    s.format("DisplayAsHalfWidth"); CHECK(s.display()==U"ﾆﾎﾝｺﾞ");
    s.format("DisplayAsFullAlphanumeric");CHECK(s.display()==U"ｎｉｈｏｎｇｏ");
    s.format("DisplayAsHalfAlphanumeric"); CHECK(s.display()==U"nihongo");
    s.edit("Cancel");CHECK(!s.converting() && s.display()==U"にほんご");
    s.edit("Cancel"); CHECK(s.empty());
    type("kyounohashi");
    Results r={{{4,U"今日の"},{2,U"箸"}},{{4,U"今日の"},{2,U"橋"}},{{4,U"京の"},{2,U"箸"}}};
    s.convert(r,true); CHECK(s.focus==1 && s.display()==U"今日の箸");
    s.select("ConvertNext"); CHECK(s.display()==U"今日の橋");
    s.select("ConvertNext"); CHECK(s.display()==U"京の箸");
    s.select("SegmentFocusRight");s.select("ConvertNext"); CHECK(s.display()==U"京の橋");
    s.select("SegmentFocusLeft");s.resize(-1);
    CHECK(s.segments[0].reading==U"きょう"); CHECK(s.segments[1].reading==U"のはし");
    s.resize(-1); CHECK(s.segments[0].reading==U"きょ");
    s.resize(-1); CHECK(s.segments[0].reading==U"きょ");
    s.resize(1);CHECK(s.segments[0].reading==U"きょう");
    s.convert(r,false);CHECK(s.focus==0);
    s.select("SegmentFocusRight");s.format("DisplayAsFullKatakana");CHECK(s.display()==U"今日のハシ");
    s.convert({{{900,U"今日の箸"}}},true); CHECK(s.segments[0].reading==s.reading());
    s.convert({},false);CHECK(s.display()==s.reading());
    const Results choices={{{2,U"今"},{4,U"回答"},{2,U"する"}},
                           {{8,U"いま解凍する"}},{{2,U"今"},{6,U"解凍する"}}};
    Query q{U"いまかいとうする",U"パンを冷凍した。",U"",{},true,6};
    auto ranked=choices;
    preferContextVariant(q,ranked);
    CHECK(ranked.size()==3 && joined(ranked[0])==U"今解凍する" && ranked[0].size()==2);
    CHECK(joined(ranked[1])==U"今回答する" && joined(ranked[2])==U"いま解凍する");
    for(auto ctx:{U"",U"質問がある。",U"冷凍方法についての問い合わせ。",U"冷凍した。次は別の話。"}) {
        ranked=choices; q.left=ctx; preferContextVariant(q,ranked);
        CHECK(joined(ranked[0])==U"今回答する");
    }
    q.left=U"ZIPファイルを保存した。";
    ranked=choices; ranked.pop_back(); preferContextVariant(q,ranked);
    CHECK(ranked.size()==2 && joined(ranked[0])==U"今回答する");
    ranked=choices; q.ai=false; preferContextVariant(q,ranked);
    CHECK(joined(ranked[0])==U"今回答する");
    TestLanguages detector;
    auto multi=[&](string keys,Text context=U"",bool letters=true) {
        s.reset(); s.multiType=&detector; s.lettersFirst=letters; s.left=context;
        for(char c:keys) s.insert(c,s.keys.size()*70);
    };
    multi("neko");
    CHECK(s.display()==U"neko" && s.commitText()==U"neko" && s.reading()==U"ねこ");
    CHECK(!s.englishSpace() && s.query(true,6).reading==U"ねこ");
    s.insert('n',1000); s.edit("Backspace");
    CHECK(s.display()==U"ねこ" && s.commitText()==U"ねこ");
    multi("neko",U"",false); CHECK(s.display()==U"ねこ");
    multi("i"); CHECK(s.englishSpace() && s.commitText()==U"i");
    multi("i",U"今は"); CHECK(!s.englishSpace() && s.display()==U"い");
    multi("think"); CHECK(s.display()==U"think" && s.englishSpace());
    s.edit("MoveCursorLeft"); CHECK(!s.englishSpace() && s.caret()==4);
    s.edit("Backspace"); CHECK(s.raw=="thik" && s.keys.size()==4 && s.cursor==3);
    multi("kyouhagoogledes");
    CHECK(s.display()==U"きょうはgoogleでs" && s.caret()==12);
    CHECK(s.query(false,6).reading==s.display() && s.query(true,6).reading!=s.display());
    CHECK(s.original(4,6)=="google" && s.original(10,2)=="des");
    s.edit("MoveCursorLeft"); s.edit("MoveCursorLeft");
    CHECK(s.cursor==12 && s.caret()==10);
    s.edit("Backspace"); CHECK(s.raw=="kyouhagoogldes");
    multi("iPhonewotsukau");
    CHECK(s.display()==U"iPhoneをつかう" && s.query(true,6).reading==s.display());
    s.convert({{{6,U"iPhone"},{4,U"を使う"}}},false);
    CHECK(s.segments.size()==2 && s.display()==U"iPhoneを使う");
    s.select("SegmentFocusRight"); s.format("DisplayAsHalfAlphanumeric");
    CHECK(s.display()==U"iPhonewotsukau");
    s.disableMultiType();
    CHECK(!s.converting() && s.original(0,s.reading().size())=="iPhonewotsukau");
    multi("broken"); CHECK(s.original(0,s.reading().size())=="broken");
    multi("i"); s.disableMultiType(); CHECK(!s.englishSpace() && s.display()==U"い");
    multi("i"); s.edit("Backspace"); CHECK(!s.multiType && s.empty());
    type("neko"); CHECK(s.display()==U"ねこ" && !s.multiType);
    type("nihongo");
    s.convert({{{4,U"日本語"}},{{4,U"日本"},{1,U"語学"}},{{3,U"日本画"}}},false);
    s.select("ConvertNext"); CHECK(s.display()==U"日本語学");
    s.select("ConvertNext"); CHECK(s.display()==U"日本画");
    multi("kyouhagoogledes");
    s.convert({{{4,U"今日は"},{3,U"Google"},{2,U"です"}},{{4,U"京は"},{5,U"グーグルです"}}},false);
    CHECK(s.segments.size()==1 && s.display()==U"今日はGoogleです");
    s.select("ConvertNext"); CHECK(s.display()==U"京はグーグルです");
    RecentPhrases history;
    history.remember(U"おせわになっております",U"お世話になっております");
    CHECK(history.lookup(U"お").size()==1 && history.lookup(U"お").front()==U"お世話になっております");
    CHECK(history.lookup(U"おせわになっております").empty() && history.lookup(U"に").empty());
    Results answers={{{1,U"御"}},{{1,U"尾"}}};
    auto listed=tabRows(answers,U"お","o",history.lookup(U"お"),{U"音"},false);
    CHECK(listed.size()==5 && joined(listed.front())==U"御" && joined(listed[2])==U"お世話になっております");
    listed=tabRows(answers,U"お","o",history.lookup(U"お"),{U"音"},true);
    CHECK(joined(listed.front())==U"尾" && joined(listed.back())==U"御");
    listed=tabRows({},U"12","12",{}, {U"12月"},false);
    CHECK(listed.size()==2 && joined(listed.front())==U"12" && joined(listed.back())==U"１２");
    std::cout<<n<<" examples passed\n";
    std::mt19937 gen(42);
    std::vector<string> actions={"MoveCursorToBeginning","MoveCursorLeft","MoveCursorRight","MoveCursorToEnd","Backspace","Delete","Cancel"};
    std::vector<string> nav={"ConvertNext","ConvertPrev","SegmentFocusLeft","SegmentFocusRight","ConvertNextPage","ConvertPrevPage"};
    type("");
    for(int i=0;i<20000;++i) {
        int k=gen()%12;
        if(!s.converting()){
            if(k<7) s.insert("kanjyoswtn!"[gen()%11],i);
            else if(k<11) s.edit(actions[gen()%actions.size()]);
            else s.convert({},true);
        } else {
            if(k<6) s.select(nav[k]);
            else if(k<8) s.resize(k==6?1:-1);
            else if(k==8) s.format("DisplayAsHalfWidth");
            else s.revert();
        }
        CHECK(s.keys.size()==s.raw.size() && s.cursor<=s.raw.size());
        CHECK(s.caret()<=s.display().size());
        if(s.converting()){
            Text reading;
            for(auto& seg:s.segments){
                CHECK(seg.start==reading.size() && !seg.reading.empty());
                CHECK(seg.index<seg.choices.size());reading+=seg.reading;
            }
            CHECK(reading==s.reading() && s.focus<s.segments.size());
        }
    }
    std::cout<<"20000 random input/edit/convert operations passed\n";
}
