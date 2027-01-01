// SPDX-License-Identifier: AGPL-3.0-only
#pragma once
#include "Input.hpp"

struct AsteriaSwitchless;

namespace ast {
// Construct on the engine queue. Once opened, the upstream handle is
// read-only and its C API permits calls from the input thread.
class MultiType final : public LanguageDetector {
    AsteriaSwitchless* handle;
public:
    explicit MultiType(const string& data);
    MultiType(const MultiType&)=delete;
    MultiType& operator=(const MultiType&)=delete;
    ~MultiType() override;
    bool ready() const { return handle!=nullptr; }
    vector<Piece> split(const string& raw,const Text& left,bool finished) const override;
    bool japanese(const string& raw,const Text& left) const override;
    bool spaceEndsWord(const string& raw,const Text& left) const override;
};
} // namespace ast
