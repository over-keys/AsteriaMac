// SPDX-License-Identifier: AGPL-3.0-only
#include "MultiType.hpp"
#include "asteria_engine.h"

namespace ast {
MultiType::MultiType(const string& data) : handle(nullptr) {
    if(asteria_engine_abi_version()==ASTERIA_ENGINE_ABI_VERSION) {
        const string dict=data+"/asteria_system.dict";
        handle=asteria_switchless_open(dict.c_str(),data.c_str());
    }
}
MultiType::~MultiType() {
    if(handle) asteria_switchless_close(handle);
}
vector<LanguageDetector::Piece> MultiType::split(const string& raw,const Text& left,bool finished) const {
    if(!handle || raw.empty()) return {};
    vector<uint32_t> ends(raw.size());
    vector<uint8_t> english(raw.size());
    size_t n=asteria_switchless_split(handle,raw.c_str(),utf8(left).c_str(),finished,
                                      ends.data(),english.data(),ends.size());
    if(n==0 || n>ends.size() || ends[n-1]!=raw.size()) return {};
    vector<Piece> pieces;
    for(size_t i=0;i<n;++i) {
        if(ends[i]<=(i?ends[i-1]:0)) return {};
        pieces.push_back({ends[i],english[i]!=0});
    }
    return pieces;
}
bool MultiType::japanese(const string& raw,const Text& left) const {
    return !handle || asteria_switchless_is_japanese(handle,raw.c_str(),utf8(left).c_str())!=0;
}
bool MultiType::spaceEndsWord(const string& raw,const Text& left) const {
    return handle && asteria_switchless_space_ends_word(handle,raw.c_str(),utf8(left).c_str())!=0;
}
} // namespace ast
