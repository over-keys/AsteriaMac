// SPDX-License-Identifier: AGPL-3.0-only
#pragma once
#include "Input.hpp"
#include "asteria_engine.h"
#include <atomic>
#include <memory>
#include <mutex>

namespace ast {
struct Output {
    Results rows;
    bool ranked=false, fromDictionary=false;
};
struct Correction { size_t begin, length; Text right; };
class Engine {
    string dataPath;
    bool light=false;
    AsteriaEngine* dictionary=nullptr;
    AsteriaEngine* ai=nullptr;
    // Conversion is serialized. Cancellation can arrive from a different IMK client.
    mutable std::mutex lock;
    mutable const std::atomic_bool* active=nullptr;
    static Results request(AsteriaEngine*,const Query&,unsigned,bool&);
public:
    explicit Engine(const string& data,const string& history,bool loadAI=true,const string& lightRuntime={});
    ~Engine();
    Engine(const Engine&)=delete;
    Engine& operator=(const Engine&)=delete;
    bool gpu() const;
    bool lightweight() const { return light; }
    void idleUnload(int seconds) const;
    vector<Text> predict(const Text& reading) const;
    int proofread(const Text& left,const Text& reading,const Text& text,vector<Correction>& result) const;
    int status(bool useAI) const;
    void cancel(const std::atomic_bool& owner) const;
    Output run(const Query&,const std::atomic_bool& cancelled,unsigned timeout=1800) const;
    void learn(const Session&) const;
};
} // namespace ast
