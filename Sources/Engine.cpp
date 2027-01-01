// SPDX-License-Identifier: AGPL-3.0-only
#include "Engine.hpp"
#include <thread>

extern "C" int asteria_mac_has_gpu(void);
extern "C" AsteriaEngineResult* asteria_mac_predict(const char*,const char*);

namespace ast {
Engine::Engine(const string& data,const string& history,bool loadAI,const string& lightRuntime)
    :dataPath(data),light(!lightRuntime.empty()) {
    if(asteria_engine_abi_version()!=ASTERIA_ENGINE_ABI_VERSION)
        throw std::runtime_error("Incompatible engine ABI");
    auto path=data+"/asteria_system.dict";
    dictionary=asteria_engine_open(path.c_str(),nullptr,nullptr,"standard",0,nullptr,0);
    if(loadAI && std::ifstream(data+(light?"/mitsume/lexicon.dict":"/genmai-310M-q8_0.gguf")).good()) {
        ai=asteria_engine_open(path.c_str(),data.c_str(),light?lightRuntime.c_str():nullptr,"standard",light?0:2,
                               history.empty()?nullptr:history.c_str(),1);
    }
}
Engine::~Engine() {
    asteria_engine_close(ai);
    asteria_engine_close(dictionary);
}
bool Engine::gpu() const {
    return !light && status(true)==ASTERIA_ENGINE_STATUS_READY && asteria_mac_has_gpu()!=0;
}
void Engine::idleUnload(int seconds) const {
    if(ai && !light) asteria_engine_set_idle_unload(ai,seconds);
}
vector<Text> Engine::predict(const Text& reading) const {
    vector<Text> candidates;
    std::unique_ptr<AsteriaEngineResult,decltype(&asteria_engine_result_free)> result(
        asteria_mac_predict(dataPath.c_str(),utf8(kata(reading)).c_str()),asteria_engine_result_free);
    if(!result) return candidates;
    for(size_t i=0;i<asteria_engine_result_count(result.get());++i) {
        if(auto word=asteria_engine_result_surface(result.get(),i))
            append(candidates,unicode(word));
    }
    return candidates;
}
int Engine::proofread(const Text& left,const Text& reading,const Text& text,vector<Correction>& result) const {
    result.clear();
    if(light || status(true)!=ASTERIA_ENGINE_STATUS_READY) return ASTERIA_ENGINE_NO_AI;
    AsteriaEngineMiswritten *ptr=nullptr;
    int rc=asteria_engine_find_miswritten(ai,utf8(left).c_str(),utf8(reading).c_str(),utf8(text).c_str(),5000,&ptr);
    std::unique_ptr<AsteriaEngineMiswritten,decltype(&asteria_engine_miswritten_free)> found(ptr,asteria_engine_miswritten_free);
    if(rc!=ASTERIA_ENGINE_OK || !ptr) return rc==ASTERIA_ENGINE_OK ? ASTERIA_ENGINE_FAILED : rc;
    size_t end=0;
    for(size_t i=0;i<asteria_engine_miswritten_count(ptr);++i) {
        const size_t a=asteria_engine_miswritten_begin(ptr,i), n=asteria_engine_miswritten_length(ptr,i);
        const char* replacement=asteria_engine_miswritten_right(ptr,i);
        if(a<end || a>=text.size() || !n || n>text.size()-a || !replacement || !*replacement) continue;
        result.push_back({a,n,unicode(replacement)});
        end=a+n;
    }
    return rc;
}
int Engine::status(bool useAI) const {return asteria_engine_status(useAI?ai:dictionary);}
void Engine::cancel(const std::atomic_bool& owner) const {
    std::lock_guard<std::mutex> guard(lock);
    if(ai && active==&owner) asteria_engine_cancel(ai);
}
Results Engine::request(AsteriaEngine* handle,const Query& q,unsigned ms,bool& ranked) {
    Results values;
    if(!handle || q.reading.empty()) return values;
    vector<string> chars;
    vector<AsteriaEngineKey> strokes;
    for(auto& k:q.keys) chars.emplace_back(1,k.key);
    for(size_t i=0;i<chars.size();++i) strokes.push_back({chars[i].c_str(),q.keys[i].time});
    auto reading=utf8(q.reading),left=utf8(q.left),following=utf8(q.following);
    AsteriaEngineResult* ptr=nullptr;
    int rc=asteria_engine_choose(handle,strokes.data(),strokes.size(),reading.c_str(),
        left.c_str(),following.c_str(),nullptr,0,ms,&ptr);
    if(rc!=ASTERIA_ENGINE_OK || !ptr) return values;
    std::unique_ptr<AsteriaEngineResult,decltype(&asteria_engine_result_free)> result(ptr,asteria_engine_result_free);
    ranked=asteria_engine_result_ai(ptr)==ASTERIA_ENGINE_AI_RANKED;
    for(size_t i=0;i<asteria_engine_result_count(ptr);++i) {
        Sentence s;
        for(size_t j=0;j<asteria_engine_result_segment_count(ptr,i);++j) {
            auto len=asteria_engine_result_segment_reading_chars(ptr,i,j);
            const char* part=asteria_engine_result_segment_surface(ptr,i,j);
            if(!len || !part || !*part) { s.clear(); break; }
            s.push_back({len,unicode(part)});
        }
        if(!s.empty()) values.push_back(std::move(s));
    }
    return values;
}
Output Engine::run(const Query& q,const std::atomic_bool& cancelled,unsigned timeout) const {
    using namespace std::chrono;
    Output out;
    // The dictionary can answer while the independent AI worker warms up.
    if(!cancelled && q.ai && status(true)==ASTERIA_ENGINE_STATUS_READY) {
        {
            std::lock_guard<std::mutex> guard(lock);
            if(cancelled) return {};
            active=&cancelled;
        }
        struct ClearOwner {
            const Engine& engine;
            ~ClearOwner() {
                std::lock_guard<std::mutex> guard(engine.lock);
                engine.active=nullptr;
            }
        } clear{*this};
        asteria_engine_set_think_preset(ai,q.preset);
        if(!cancelled) out.rows=request(ai,q,timeout,out.ranked);
    }
    if(cancelled) return {};
    if(out.rows.empty()) {
        auto end=steady_clock::now()+milliseconds(600);
        while(!cancelled && status(false)==ASTERIA_ENGINE_STATUS_LOADING && steady_clock::now()<end)
            std::this_thread::sleep_for(milliseconds(12));
        if(cancelled || status(false)!=ASTERIA_ENGINE_STATUS_READY) return {};
        out.rows=request(dictionary,q,450,out.ranked);
        out.fromDictionary=true;
    }
    if(cancelled) return {};
    preferContextVariant(q,out.rows);
    return out;
}
void Engine::learn(const Session& s) const {
    if(!ai || !s.converting() || status(true)!=ASTERIA_ENGINE_STATUS_READY) return;
    vector<string> values;
    vector<AsteriaEngineLearnSegment> segments;
    for(auto& part:s.segments) {
        values.push_back(utf8(kata(part.reading)));
        values.push_back(utf8(part.value()));
        values.push_back(utf8(part.first));
    }
    for(size_t i=0;i<values.size();i+=3)
        segments.push_back({values[i].c_str(),values[i+1].c_str(),values[i+2].c_str()});
    auto reading=utf8(s.reading()), left=utf8(s.left);
    asteria_engine_learn(ai,reading.c_str(),left.c_str(),segments.data(),segments.size());
}
} // namespace ast
