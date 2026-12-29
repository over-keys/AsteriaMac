// SPDX-License-Identifier: AGPL-3.0-only
#pragma once
#include "Input.hpp"
#include "asteria_engine.h"
#include <atomic>
#include <memory>

namespace ast {
struct Output {
    Results rows;
    bool ranked=false, fromDictionary=false;
};
class Engine {
    AsteriaEngine* dictionary=nullptr;
    AsteriaEngine* ai=nullptr;
    static Results request(AsteriaEngine*,const Query&,unsigned,bool&);
public:
    explicit Engine(const string& data,const string& history,bool loadAI=true);
    ~Engine();
    Engine(const Engine&)=delete;
    Engine& operator=(const Engine&)=delete;
    bool gpu() const;
    int status(bool useAI) const;
    void cancel() const;
    Output run(const Query&,const std::atomic_bool& cancelled,unsigned timeout=1800) const;
    void learn(const Session&) const;
};
} // namespace ast
