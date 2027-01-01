// Test the transport independently from the actual model (Tests/engine.cpp).
#include "Engine.hpp"
#include <cassert>
#include <iostream>
#include <thread>
using namespace ast;
struct AsteriaEngine { bool ai; };
struct AsteriaEngineResult { bool ranked; };
static int calls=0,freed=0,closed=0,preset=0,learned=0;
static bool timeout=false;
static std::atomic<bool> blocked{false},entered{false},aborted{false};
static int state=ASTERIA_ENGINE_STATUS_READY;
extern "C" {
uint32_t asteria_engine_abi_version(){return ASTERIA_ENGINE_ABI_VERSION;}
int asteria_mac_has_gpu(){return 1;}
AsteriaEngineResult* asteria_mac_predict(const char*,const char*) { return nullptr; }
const char* asteria_engine_result_surface(const AsteriaEngineResult*,size_t) { return nullptr; }
void asteria_engine_set_idle_unload(AsteriaEngine*,int) {}
int asteria_engine_find_miswritten(AsteriaEngine*,const char*,const char*,const char*,uint32_t,AsteriaEngineMiswritten**){
    return ASTERIA_ENGINE_NO_AI;
}
void asteria_engine_miswritten_free(AsteriaEngineMiswritten*) {}
size_t asteria_engine_miswritten_count(const AsteriaEngineMiswritten*) {return 0;}
uint32_t asteria_engine_miswritten_begin(const AsteriaEngineMiswritten*,size_t) {return 0;}
uint32_t asteria_engine_miswritten_length(const AsteriaEngineMiswritten*,size_t) {return 0;}
const char* asteria_engine_miswritten_right(const AsteriaEngineMiswritten*,size_t) {return nullptr;}
AsteriaEngine* asteria_engine_open(const char* path,const char* model,const char*,const char* tier,int gpu,
                                   const char* history,int defaults) {
    assert(string(path).find("/asteria_system.dict")!=string::npos);
    assert(string(tier)=="standard");
    if(model) assert(gpu==2 && defaults && history);
    else assert(!gpu && !history && !defaults);
    return new AsteriaEngine{model!=nullptr};
}
void asteria_engine_close(AsteriaEngine* h){delete h; ++closed;}
void asteria_engine_cancel(AsteriaEngine* h){assert(h && h->ai); aborted=true;}
int asteria_engine_status(const AsteriaEngine* h) {return !h?2:(h->ai?state:1);}
void asteria_engine_set_think_preset(AsteriaEngine*,int level){preset=level;}
int asteria_engine_choose(AsteriaEngine* h,const AsteriaEngineKey* keys,size_t n,
    const char* reading,const char* left,const char* following,const AsteriaEngineSentence*,size_t,
    uint32_t ms,AsteriaEngineResult** out) {
    ++calls;
    assert(string(reading)=="はし" && string(left)=="川の" && string(following)=="を渡る");
    assert(n==5 && string(keys[4].key)=="i" && keys[4].time_ms==140);
    if(h->ai && blocked) {
        entered=true;
        auto end=std::chrono::steady_clock::now()+std::chrono::milliseconds(ms);
        while(!aborted && std::chrono::steady_clock::now()<end) std::this_thread::yield();
        return ASTERIA_ENGINE_TIMEOUT;
    }
    if(h->ai && timeout) return ASTERIA_ENGINE_TIMEOUT;
    if(!h->ai) assert(ms==450);
    *out=new AsteriaEngineResult{h->ai}; return ASTERIA_ENGINE_OK;
}
int asteria_engine_result_ai(const AsteriaEngineResult* r){return r->ranked?0:1;}
size_t asteria_engine_result_count(const AsteriaEngineResult*){return 2;}
size_t asteria_engine_result_segment_count(const AsteriaEngineResult*,size_t){return 1;}
uint32_t asteria_engine_result_segment_reading_chars(const AsteriaEngineResult*,size_t,size_t){return 2;}
const char* asteria_engine_result_segment_surface(const AsteriaEngineResult* r,size_t i,size_t) {
    return r->ranked==(i==0)?"橋":"箸";
}
void asteria_engine_result_free(AsteriaEngineResult* r){delete r;++freed;}
int asteria_engine_learn(AsteriaEngine* h,const char* reading,const char* left,
    const AsteriaEngineLearnSegment* seg,size_t n) {
    assert(h->ai && n==1 && string(reading)=="はし" && string(left)=="川の");
    assert(string(seg->reading)=="ハシ" && string(seg->chosen)=="箸" && string(seg->first)=="橋");
    ++learned;return 0;
}
}
int main(int argc,char** argv){
    if(argc!=2) return 1;
    Tables t("Resources");
    Session s(t);
    for(char c:string("hashi")) s.insert(c,100+10*s.keys.size());
    s.left=U"川の";s.following=U"を渡る";
    {
        Engine e(argv[1],"history");
        std::atomic_bool stopped{false};
        auto q=s.query(true,7);
        auto a=e.run(q,stopped);
        assert(e.gpu() && a.ranked && !a.fromDictionary && preset==7);
        s.convert(a.rows,true);
        assert(s.display()==U"橋");
        s.select("ConvertNext");e.learn(s);assert(learned==1);
        timeout=true;
        a=e.run(q,stopped);
        assert(a.fromDictionary && joined(a.rows[0])==U"箸" && calls==3);
        state=ASTERIA_ENGINE_STATUS_FAILED;
        a=e.run(q,stopped);assert(a.fromDictionary && calls==4);
        state=ASTERIA_ENGINE_STATUS_LOADING;
        auto before=std::chrono::steady_clock::now();
        a=e.run(q,stopped);assert(a.fromDictionary && calls==5);
        assert(std::chrono::steady_clock::now()-before<std::chrono::milliseconds(200));
        stopped=true;
        assert(e.run(q,stopped).rows.empty() && calls==5);
        stopped=false;state=ASTERIA_ENGINE_STATUS_READY;
        a=e.run(s.query(false,6),stopped);assert(a.fromDictionary && calls==6);
        blocked=true;
        std::thread caller([&]{a=e.run(q,stopped);});
        while(!entered) std::this_thread::yield();
        std::atomic_bool other{true};
        e.cancel(other);
        assert(!aborted);
        stopped=true;
        e.cancel(stopped);
        caller.join();
        assert(aborted && a.rows.empty() && calls==7);
        std::cout<<"Immediate dictionary and request-specific cancellation passed"<<std::endl;
    }
    assert(closed==2 && freed==5);
    std::cout<<"FFI fixture: ranking, context, keys, learning, timeout, failure, cancellation and ownership passed\n";
}
