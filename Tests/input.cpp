#include "Input.hpp"
#include <iostream>
#include <random>
using namespace ast;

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
