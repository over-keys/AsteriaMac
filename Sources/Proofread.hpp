// SPDX-License-Identifier: AGPL-3.0-only
#pragma once
#import <CoreFoundation/CFStringTokenizer.h>
#import "Panel.hpp"
#include "Engine.hpp"

// Only the explicitly selected sentence is passed to the local engine.
// Preserve kana and punctuation verbatim; Latin transcription is only
// needed for words containing kanji. The engine verifies reading alignment.
namespace proof {
static NSString *reading(NSString *text) {
    NSLocale *locale=[NSLocale localeWithLocaleIdentifier:@"ja_JP"];
    CFStringTokenizerRef tokenizer=CFStringTokenizerCreate(kCFAllocatorDefault,
        (__bridge CFStringRef)text,CFRangeMake(0,(CFIndex)text.length),
        kCFStringTokenizerUnitWord | kCFStringTokenizerAttributeLatinTranscription,
        (__bridge CFLocaleRef)locale);
    if(!tokenizer) return nil;
    NSMutableString *result=[NSMutableString string];
    NSUInteger end=0;
    @try {
        while(CFStringTokenizerAdvanceToNextToken(tokenizer)!=kCFStringTokenizerTokenNone) {
            CFRange span=CFStringTokenizerGetCurrentTokenRange(tokenizer);
            if(span.location<0 || span.length<=0) return nil;
            NSUInteger a=(NSUInteger)span.location,n=(NSUInteger)span.length;
            if(a<end || a>text.length || n>text.length-a) return nil;
            [result appendString:[text substringWithRange:NSMakeRange(end,a-end)]];
            NSString *part=[text substringWithRange:NSMakeRange(a,n)];
            end=a+n;
            BOOL kanji=NO;
            for(NSUInteger i=0;i<n;++i) {
                unichar c=[part characterAtIndex:i];
                if((c>=0x3400 && c<=0x9fff) || (c>=0xf900 && c<=0xfaff)) { kanji=YES; break; }
            }
            if(kanji) {
                id latin=CFBridgingRelease(CFStringTokenizerCopyCurrentTokenAttribute(
                    tokenizer,kCFStringTokenizerAttributeLatinTranscription));
                if(![latin isKindOfClass:NSString.class] || ![latin length]) return nil;
                NSMutableString *kana=[latin mutableCopy];
                if(!CFStringTransform((__bridge CFMutableStringRef)kana,NULL,
                                      kCFStringTransformLatinHiragana,false)) return nil;
                part=kana;
            }
            [result appendString:part];
        }
        [result appendString:[text substringFromIndex:end]];
    } @finally { CFRelease(tokenizer); }
    return result;
}
static BOOL allowed() {
    return enabled(@"AI") && !enabled(@"Private") && !IsSecureEventInputEnabled();
}
static BOOL oneSentence(NSString *text) {
    if(!text.length || [text rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location!=NSNotFound ||
       [text rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location!=NSNotFound) return NO;
    NSRange stop=[text rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"。！？!?"]];
    if(stop.location==NSNotFound) return YES;
    NSString *tail=[text substringFromIndex:NSMaxRange(stop)];
    return [tail rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"。！？!?」』）” 　"] invertedSet]].location==NSNotFound;
}
}

@interface AsteriaProofreader : NSObject
- (BOOL)begin:(IMKInputController *)controller engine:(std::shared_ptr<ast::Engine>)engine;
- (void)cancel;
- (BOOL)active;
- (BOOL)ready;
- (BOOL)handleEvent:(NSEvent *)event client:(id)sender;
@end

@implementation AsteriaProofreader {
    __weak IMKInputController *_controller;
    id<IMKTextInput> _client;
    NSRange _range;
    NSString *_original;
    AsteriaPanel *_panel;
    std::shared_ptr<std::atomic_bool> _cancelled;
    std::vector<ast::Correction> _changes;
    std::vector<NSRange> _spans;
    std::vector<bool> _accepted;
    NSUInteger _lastReviewKey;
}
- (BOOL)active { return _cancelled!=nullptr; }
- (BOOL)ready { return [self active] && _accepted.size()<_changes.size(); }
- (void)cancel {
    if(_cancelled) _cancelled->store(true);
    _cancelled.reset();
    _controller=nil; _client=nil; _original=nil;
    _changes.clear(); _accepted.clear(); _spans.clear();
    [_panel orderOut:nil];
    _panel=nil;
}
- (NSAttributedString *)selection {
    @try {
        if(!proof::allowed() || !_client || [_controller client]!=_client ||
           !NSEqualRanges([_client selectedRange],_range)) return nil;
        NSAttributedString *value=[_client attributedSubstringFromRange:_range];
        if(![value isKindOfClass:NSAttributedString.class] || value.length!=_range.length) return nil;
        if(_original && [value.string compare:_original options:NSLiteralSearch]!=NSOrderedSame) return nil;
        return value;
    } @catch(NSException *error) { return nil; }
}
- (void)message:(NSString *)message {
    [_panel preview:message waiting:NO rect:cursorRect(_client,_range.location)];
    auto token=_cancelled;
    __weak AsteriaProofreader *weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2400LL*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if(!token->load()) [weakSelf cancel];
    });
}
- (void)showChange {
    size_t index=_accepted.size();
    NSString *old=[_original substringWithRange:_spans[index]];
    NSString *value=ns(_changes[index].right);
    NSString *line=[NSString stringWithFormat:@"%lu/%lu   %@ → %@    Space 採用   Return 次へ   Esc 取消",
        (unsigned long)index+1,(unsigned long)_changes.size(),old,value];
    [_panel preview:line waiting:NO rect:cursorRect(_client,_range.location)];
}
- (void)receive:(const std::vector<ast::Correction>&)corrections status:(int)status {
    if(![self selection]) { [self cancel]; return; }
    if(status!=ASTERIA_ENGINE_OK) {
        [self message:status==ASTERIA_ENGINE_NO_AI ? @"校正には高精度モデルが必要です" :
            status==ASTERIA_ENGINE_INVALID ? @"選択した文の読みを取得できませんでした" :
            @"校正を完了できませんでした。もう一度お試しください"];
        return;
    }
    // The engine returns Unicode scalar offsets. IMK accepts UTF-16 indices.
    const auto text=asText(_original);
    size_t end=0;
    for(const auto& c:corrections) {
        if(c.begin<end || c.begin>=text.size() || !c.length || c.length>text.size()-c.begin ||
           c.right.empty() || c.right==text.substr(c.begin,c.length)) continue;
        NSRange span=NSMakeRange(ns(text.substr(0,c.begin)).length,ns(text.substr(c.begin,c.length)).length);
        if(!NSEqualRanges(span,[_original rangeOfComposedCharacterSequencesForRange:span])) continue;
        _changes.push_back(c);
        _spans.push_back(span);
        end=c.begin+c.length;
    }
    if(_changes.empty()) [self message:@"変換の修正候補はありません"];
    else [self showChange];
}
- (BOOL)begin:(IMKInputController *)controller engine:(std::shared_ptr<ast::Engine>)engine {
    [self cancel];
    if(!proof::allowed() || !engine) return NO;
    _controller=controller;
    _client=[controller client];
    @try { _range=[_client selectedRange]; }
    @catch(NSException *error) { [self cancel]; return NO; }
    if(!_range.length || _range.length>256 || _range.location>NSNotFound-_range.length) {
        [self cancel]; return NO;
    }
    _original=[[self selection].string copy];
    if(!proof::oneSentence(_original)) { [self cancel]; return NO; }
    _cancelled=std::make_shared<std::atomic_bool>(false);
    _panel=[AsteriaPanel new];
    if(engine->lightweight() || engine->status(true)!=ASTERIA_ENGINE_STATUS_READY) {
        [self message:engine->lightweight() ? @"校正には高精度モデルが必要です" : @"AI の準備ができてから校正してください"];
        return YES;
    }
    [_panel preview:@"校正中...    Esc 取消" waiting:YES rect:cursorRect(_client,_range.location)];
    NSString *text=_original;
    auto token=_cancelled;
    __weak AsteriaProofreader *weakSelf=self;
    // find_miswritten yields to choose. Running on the conversion queue would
    // instead make typing wait for the entire proofread request.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        @autoreleasepool {
            if(token->load()) return;
            auto result=std::make_shared<std::vector<ast::Correction>>();
            int status=ASTERIA_ENGINE_INVALID;
            @try {
                NSString *reading=proof::allowed() ? proof::reading(text) : nil;
                if(!token->load() && proof::allowed() && reading.length)
                    status=engine->proofread({},asText(reading),asText(text),*result);
            } @catch(NSException *error) { status=ASTERIA_ENGINE_FAILED; }
            dispatch_async(dispatch_get_main_queue(),^{
                if(!token->load()) [weakSelf receive:*result status:status];
            });
        }
    });
    return YES;
}
- (BOOL)handleEvent:(NSEvent *)event client:(id)sender {
    if(event.isARepeat && _lastReviewKey==event.keyCode+1) return YES;
    _lastReviewKey=0;
    if(![self active]) return NO;
    if(sender!=_client || !proof::allowed()) { [self cancel]; return NO; }
    const bool accept=event.keyCode==kVK_Space;
    const bool skip=event.keyCode==kVK_Return || event.keyCode==kVK_ANSI_KeypadEnter;
    if(event.keyCode==kVK_Escape) { [self cancel]; return YES; }
    if(!(accept || skip) || event.modifierFlags & (NSEventModifierFlagCommand|NSEventModifierFlagControl|
                                                 NSEventModifierFlagOption|NSEventModifierFlagShift)) {
        [self cancel]; return NO;
    }
    _lastReviewKey=event.keyCode+1;
    if(event.isARepeat || ![self ready]) return YES;
    NSAttributedString *current=[self selection];
    if(!current || !_panel.isVisible) { [self cancel]; return YES; }
    _accepted.push_back(accept);
    if([self ready]) { [self showChange]; return YES; }
    // Apply once, last span first. Esc or a selection change cancels the
    // entire batch, including previously accepted suggestions.
    NSMutableAttributedString *replacement=[current mutableCopy];
    BOOL changed=NO;
    for(size_t i=_changes.size();i-->0;) {
        if(!_accepted[i]) continue;
        [replacement replaceCharactersInRange:_spans[i] withString:ns(_changes[i].right)];
        changed=YES;
    }
    NSRange range=_range;
    [self cancel];
    if(changed && proof::allowed()) {
        @try { [sender insertText:replacement replacementRange:range]; }
        @catch(NSException *error) { NSBeep(); }
    }
    return YES;
}
@end
