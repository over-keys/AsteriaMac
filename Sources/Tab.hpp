// SPDX-License-Identifier: AGPL-3.0-only
#pragma once
#include "Input.hpp"
namespace ast {
// Recent whole conversions are scoped to this IMK client and kept in memory.
// Don't teach the converter that a prefix is a reading for an entire sentence.
class RecentPhrases {
    vector<std::pair<Text,Text>> phrases;
public:
    void remember(const Text& reading,const Text& value) {
        if(reading.size()<3 || reading.size()>128 || value.empty() || value.size()>128) return;
        if(std::none_of(reading.begin(),reading.end(),[](char32_t c){return c>=U'ぁ' && c<=U'ゖ';})) return;
        auto match=std::make_pair(reading,value);
        phrases.erase(std::remove(phrases.begin(),phrases.end(),match),phrases.end());
        phrases.insert(phrases.begin(),match);
        if(phrases.size()>128) phrases.pop_back();
    }
    vector<Text> lookup(const Text& prefix) const {
        vector<Text> found;
        if(!prefix.empty()) for(const auto& entry:phrases) {
            if(entry.first.size()>prefix.size() && entry.first.compare(0,prefix.size(),prefix)==0)
                append(found,entry.second);
            if(found.size()==3) break;
        }
        return found;
    }
};
inline Results tabRows(const Results& rows,const Text& reading,const string& raw,
                       vector<Text> recent,const vector<Text>& predictions,bool seen) {
    const Text answer=rows.empty()?reading:joined(rows.front());
    vector<Text> values;
    auto add=[&](const Text& value) {
        if(!value.empty() && value!=answer && values.size()<7) append(values,value);
    };
    if(!seen) append(values,answer);
    const bool numeric=!raw.empty() && raw.find_first_not_of("0123456789.,:/-")==string::npos;
    if(!numeric) {
        for(size_t i=1;i<rows.size() && i<=3;++i) add(joined(rows[i]));
        for(const auto& item:predictions) append(recent,item);
        for(size_t i=0;i<recent.size() && i<3;++i) add(recent[i]);
    }
    add(unicode(raw));
    if(numeric) add(full(unicode(raw)));
    for(size_t i=1;i<rows.size() && values.size()<7;++i) add(joined(rows[i]));
    if(seen) append(values,answer);
    Results result;
    for(const auto& value:values) result.push_back({{reading.size(),value}});
    return result;
}
}
