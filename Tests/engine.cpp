#include "Engine.hpp"
#include <iostream>
#include <thread>
using namespace ast;
int main(int argc,char** argv) {
    if(argc<3) return 2;
    bool light=string(argv[2])=="--light";
    bool ai=light || string(argv[2])=="--ai";
    const char *runtime=std::getenv("ASTERIA_TEST_FRAMEWORKS");
    if(light && (!runtime || !*runtime)) return 2;
    // Hosted VMs can take far longer than a physical Mac. Keep the IME's
    // interactive budget separate from this offline model correctness test.
    constexpr unsigned testTimeoutMs=300000;
    auto loading=std::chrono::steady_clock::now();
    Engine engine(argv[1],"",ai,light?runtime:"");
    if(light!=engine.lightweight()) return 2;
    std::atomic_bool cancel{false};
    Query q{U"にほんご",U"",U"",{},ai,6};
    if(ai) {
        // Use the interactive path as soon as the independent dictionary is ready.
        for(int i=0;i<300 && engine.status(false)==ASTERIA_ENGINE_STATUS_LOADING;++i)
            std::this_thread::sleep_for(std::chrono::milliseconds(50));
        if(engine.status(true)==ASTERIA_ENGINE_STATUS_LOADING) {
            auto start=std::chrono::steady_clock::now();
            auto early=engine.run(q,cancel);
            if(early.rows.empty() || joined(early.rows.front())!=U"日本語") return 1;
            std::cout<<"During warmup first="<<utf8(joined(early.rows.front()))
                     <<" dictionary="<<early.fromDictionary<<" latency_ms="
                     <<std::chrono::duration_cast<std::chrono::milliseconds>(
                            std::chrono::steady_clock::now()-start).count()<<std::endl;
            if(!early.fromDictionary && engine.status(true)!=ASTERIA_ENGINE_STATUS_READY) return 1;
        }
    }
    for(int i=0;i<3000 && engine.status(ai)==ASTERIA_ENGINE_STATUS_LOADING;++i)
        std::this_thread::sleep_for(std::chrono::milliseconds(100));
    if(engine.status(ai)!=ASTERIA_ENGINE_STATUS_READY){std::cerr<<"loading failed\n"; return 1;}
    auto start=std::chrono::steady_clock::now();
    std::cout<<(ai?(light?"Mitsume":engine.gpu()?"Metal":"CPU"):"dictionary")<<" ready_ms="
             <<std::chrono::duration_cast<std::chrono::milliseconds>(start-loading).count()<<std::endl;
    auto out=engine.run(q,cancel,testTimeoutMs);
    auto ms=std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now()-start);
    auto valid=[ai](const Output& o) {
        if(!o.rows.empty() && (!ai || (o.ranked && !o.fromDictionary))) return true;
        std::cerr<<"No valid result. rows="<<o.rows.size()<<" ranked="<<o.ranked
                 <<" dictionary_fallback="<<o.fromDictionary<<std::endl;
        return false;
    };
    if(!valid(out)) return 1;
    bool found=false;
    for(auto& row:out.rows) if(joined(row)==U"日本語") found=true;
    std::cout<<(ai?(light?"Mitsume":engine.gpu()?"Metal":"CPU"):"dictionary")<<" first="<<utf8(joined(out.rows[0]))
             <<" n="<<out.rows.size()<<" latency_ms="<<ms.count()<<std::endl;
    if(!found || joined(out.rows[0])!=U"日本語") return 1;
    if(!ai) {
        auto list=engine.predict(U"にほん");
        if(list.empty()) return 1;
        std::cout<<"Tab dictionary completions="<<list.size()<<std::endl;
    }
    if(light) {
        vector<Correction> corrections;
        if(engine.gpu() || engine.proofread({},U"にほんご",U"日本語",corrections)!=ASTERIA_ENGINE_NO_AI) return 1;
        std::cout<<"Native Mitsume CPU conversion passed"<<std::endl;
        return 0;
    }
    if(ai) {
        for(auto& [context,expected]:vector<std::pair<Text,Text>>{
                {U"冷凍のピザを買った。",U"解凍"},
                {U"メールで質問が届いた。",U"回答"},
                {U"圧縮ファイルを受け取った。",U"解凍"}}) {
            q.reading=U"すぐにかいとうする"; q.left=context;
            out=engine.run(q,cancel,testTimeoutMs);
            if(!valid(out)) return 1;
            auto top=joined(out.rows[0]);
            std::cout<<utf8(context)<<" → "<<utf8(top)<<std::endl;
            if(top.find(expected)==Text::npos) {
                for(auto& row:out.rows) std::cerr<<utf8(joined(row))<<" ";
                std::cerr<<"expected "<<utf8(expected)<<std::endl;
                return 1;
            }
        }
        // Sample upstream notation and proofing separately from the three
        // hard context assertions. A proofreader may intentionally abstain.
        q.left.clear();
        for(Text input:{U"みっかまえ",U"だいろっかい",U"あしたの3じ"}) {
            q.reading=input;
            out=engine.run(q,cancel,testTimeoutMs);
            if(!valid(out)) return 1;
            std::cout<<"Notation "<<utf8(input)<<" -> "<<utf8(joined(out.rows.front()))<<std::endl;
        }
        vector<Correction> changes;
        int rc=engine.proofread({},U"きのうはあめだった。",U"機能は雨だった。",changes);
        std::cout<<"Proofread status="<<rc<<" suggestions="<<changes.size()<<std::endl;
        if(rc!=ASTERIA_ENGINE_OK && rc!=ASTERIA_ENGINE_TIMEOUT) return 1;
        for(const auto& change:changes)
            std::cout<<"Proofread at="<<change.begin<<" length="<<change.length<<" -> "<<utf8(change.right)<<std::endl;
    }
    return 0;
}
