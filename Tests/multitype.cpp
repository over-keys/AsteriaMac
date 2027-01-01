// SPDX-License-Identifier: AGPL-3.0-only
#include "MultiType.hpp"
#include <iostream>
using namespace ast;

int main(int argc,char** argv) {
    if(argc!=3) return 1;
    MultiType detector(argv[1]);
    if(!detector.ready()) { std::cerr<<"Could not load the MultiType dictionary\n"; return 2; }
    Tables tables(argv[2]);
    Session s(tables);
    auto type=[&](const string& raw,const Text& left=U"") {
        s.reset(); s.multiType=&detector; s.left=left;
        for(char c:raw) s.insert(c,s.keys.size()*70);
        std::cout<<"MultiType "<<raw<<" -> "<<utf8(s.display())<<" (Space ends word: "
                 <<s.englishSpace()<<")"<<std::endl;
    };
    type("i");
    if(!s.englishSpace() || s.commitText()!=U"i") return 3;
    type("i",U"今日は");
    if(s.englishSpace()) return 4;
    type("think",U"I ");
    if(s.display()!=U"think" || !s.englishSpace()) return 5;
    s.edit("Backspace");
    if(s.raw!="thin" || s.cursor!=4) return 6;
    type("kyouhagoogledekensaku");
    if(s.display()!=U"きょうはgoogleでけんさく" || s.englishSpace()) return 7;
    if(s.original(4,6)!="google" || s.caret()!=s.display().size()) return 8;
    std::cout<<"Native MultiType detection and editing passed"<<std::endl;
    return 0;
}
