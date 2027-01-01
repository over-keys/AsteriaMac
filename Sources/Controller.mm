// SPDX-License-Identifier: AGPL-3.0-only
#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import <InputMethodKit/InputMethodKit.h>
#import "Panel.hpp"
#import "Setup.hpp"
#include "Engine.hpp"
#include "MultiType.hpp"
#include "Tab.hpp"
#include <atomic>
#include <cmath>
#include <memory>

using namespace ast;
namespace {
NSString *ns(const Text& v) { return [NSString stringWithUTF8String:utf8(v).c_str()] ?: @""; }
Text asText(NSString *s) {
    if (!s.length) return {};
    const char* str=s.UTF8String;
    return str ? unicode(str) : Text{};
}
NSUserDefaults *prefs() { return NSUserDefaults.standardUserDefaults; }
bool enabled(NSString *name) { return [prefs() boolForKey:name]; }
NSString *resources() {return NSBundle.mainBundle.resourcePath;}
NSString *profile() {
    static NSString *root;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        NSString *base=NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject;
        root=[base stringByAppendingPathComponent:@"AsteriaMac"];
        [NSFileManager.defaultManager createDirectoryAtPath:root withIntermediateDirectories:YES
            attributes:@{NSFilePosixPermissions:@0700} error:nil];
    });
    return root;
}
NSString *lexicon() { return [profile() stringByAppendingPathComponent:@"UserDictionary.tsv"]; }
const Tables& inputTables() {
    static Tables tables(resources().fileSystemRepresentation);
    return tables;
}
NSString *dataDirectory() { return [resources() stringByAppendingPathComponent:@"Data"]; }
bool hasLight() {
    return [NSFileManager.defaultManager fileExistsAtPath:[NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"libmitsume_ggml.dylib"]] &&
           [NSFileManager.defaultManager fileExistsAtPath:[dataDirectory() stringByAppendingPathComponent:@"mitsume/lexicon.dict"]];
}
std::shared_ptr<Engine> backend() {
    // Keep in-flight requests alive while changing models. Rust close() joins
    // the loading worker, so releasing the last owner must not block AppKit.
    static std::mutex lock;
    static std::shared_ptr<Engine> current;
    static std::weak_ptr<Engine> warming[2];
    static bool loaded=false;
    std::lock_guard<std::mutex> guard(lock);
    bool wantAI=enabled(@"AI") && !enabled(@"Private");
    bool light=enabled(@"Light") && hasLight();
    if(!current || (wantAI && !loaded) || (!enabled(@"AI") && loaded) ||
       (wantAI && current->lightweight()!=light)) {
        // A loading worker can't exit until its warmup finishes. Reuse it
        // if the user switches back, so repeated clicks don't load N copies.
        if(loaded && current && warming[current->lightweight()].expired() &&
           current->status(true)==ASTERIA_ENGINE_STATUS_LOADING) {
            auto old=current;
            warming[old->lightweight()]=old;
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
                for(int i=0;i<1500 && old->status(true)==ASTERIA_ENGINE_STATUS_LOADING;++i)
                    [NSThread sleepForTimeInterval:0.20];
            });
        }
        string runtime=light ? NSBundle.mainBundle.privateFrameworksPath.fileSystemRepresentation : "";
        auto running=wantAI ? warming[light].lock() : nullptr;
        if(running) current=running;
        else current=std::shared_ptr<Engine>(new Engine(dataDirectory().fileSystemRepresentation,
            [profile() stringByAppendingPathComponent:@"history.dat"].fileSystemRepresentation,
            wantAI,runtime),[](Engine *old){
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{ delete old; });
            });
        loaded=wantAI;
        if(loaded) current->idleUnload(enabled(@"IdleUnload")?300:0);
    }
    return current;
}
dispatch_queue_t engineQueue() {
    static dispatch_queue_t q=dispatch_queue_create("org.asteriamac.choose",DISPATCH_QUEUE_SERIAL);
    return q;
}
// The language detector is immutable after construction. Share it across
// clients and publish on the main queue only, between compositions.
std::shared_ptr<MultiType> detector;
void prepareMultiType() {
    if(!enabled(@"MultiType") || enabled(@"Private")) return;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
            auto service=std::make_shared<MultiType>(dataDirectory().fileSystemRepresentation);
            dispatch_async(dispatch_get_main_queue(),^{ if(service->ready()) detector=service; });
        });
    });
}
string keyName(NSEvent *e) {
    static const std::map<unsigned,string> names={
        {kVK_Return,"Enter"},{kVK_ANSI_KeypadEnter,"Enter"},{kVK_Escape,"ESC"},
        {kVK_Delete,"Backspace"},{kVK_ForwardDelete,"Delete"},{kVK_Space,"Space"},
        {kVK_LeftArrow,"Left"},{kVK_RightArrow,"Right"},{kVK_UpArrow,"Up"},{kVK_DownArrow,"Down"},
        {kVK_Tab,"Tab"},{kVK_Home,"Home"},{kVK_End,"End"},{kVK_PageUp,"PageUp"},{kVK_PageDown,"PageDown"},
        {kVK_F1,"F1"},{kVK_F2,"F2"},{kVK_F3,"F3"},{kVK_F4,"F4"},{kVK_F5,"F5"},
        {kVK_F6,"F6"},{kVK_F7,"F7"},{kVK_F8,"F8"},{kVK_F9,"F9"},{kVK_F10,"F10"}
    };
    string key;
    auto found=names.find(e.keyCode);
    if(found!=names.end()) key=found->second;
    else {
        NSString *chars=e.charactersIgnoringModifiers;
        if(chars.length!=1 || [chars characterAtIndex:0]>126) return "";
        key=string(1,lower((char)[chars characterAtIndex:0]));
    }
    auto flags=e.modifierFlags;
    string prefix;
    if(flags & NSEventModifierFlagControl) prefix+="Ctrl ";
    if(flags & NSEventModifierFlagOption) prefix+="Option ";
    if((flags & NSEventModifierFlagShift) && (found!=names.end() || key=="r")) prefix+="Shift ";
    return prefix+key;
}
NSRange replacement() {return NSMakeRange(NSNotFound,0);}
// The client's coordinates refer to the entire document, even though the
// selection passed to setMarkedText is relative to the current composition.
NSRect cursorRect(id<IMKTextInput> client,NSUInteger fallback) {
    NSRect line=NSZeroRect;
    @try {
        NSRange selection=[client selectedRange];
        NSUInteger pos=selection.location==NSNotFound ? fallback : selection.location;
        [client attributesForCharacterIndex:pos lineHeightRectangle:&line];
    } @catch(NSException *ex) { line=NSZeroRect; }
    if(NSEqualRects(line,NSZeroRect) || !std::isfinite(line.origin.x) ||
       !std::isfinite(line.origin.y) || !std::isfinite(line.size.height) || line.size.height<0)
        line=NSMakeRect(NSEvent.mouseLocation.x,NSEvent.mouseLocation.y,1,20);
    return line;
}
void readContext(Session& s,id<IMKTextInput> client,NSUInteger leftLimit) {
    s.left.clear();s.following.clear();
    if(enabled(@"Private") || !enabled(@"Context")) return;
    @try {
        const NSRange sel=[client selectedRange];
        if(sel.location==NSNotFound || sel.length==NSNotFound || sel.location>10000000) return;
        const NSUInteger n=MIN(sel.location,leftLimit);
        if(n){
            NSString *text=[[client attributedSubstringFromRange:NSMakeRange(sel.location-n,n)] string];
            if(text.length && CFStringIsSurrogateLowCharacter([text characterAtIndex:0])) text=[text substringFromIndex:1];
            if(text.length<=96) s.left=asText(text);
        }
        const NSUInteger len=[client length];
        if(len!=NSNotFound && NSMaxRange(sel)<len && len<10000000) {
            NSUInteger k=MIN(32,len-NSMaxRange(sel));
            NSString *text=[[client attributedSubstringFromRange:NSMakeRange(NSMaxRange(sel),k)] string];
            if(text.length && CFStringIsSurrogateHighCharacter([text characterAtIndex:text.length-1]))
                text=[text substringToIndex:text.length-1];
            if(text.length<=32) s.following=asText(text);
        }
    } @catch(NSException *ex) { /* Some clients do not implement surrounding text. */ }
}
void addUserEntries(Results& results,const Text& reading) {
    NSString *file=[NSString stringWithContentsOfFile:lexicon() encoding:NSUTF8StringEncoding error:nil];
    NSString *key=ns(reading);
    for(NSString *line in [file componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        if([line hasPrefix:@"#"]) continue;
        NSArray<NSString*> *fields=[line componentsSeparatedByString:@"\t"];
        if(fields.count>=2 && [fields[0] isEqualToString:key] && fields[1].length)
            results.insert(results.begin(),Sentence{{reading.size(),asText(fields[1])}});
    }
}
}

#import "Proofread.hpp"

@interface AsteriaController : IMKInputController
@end
@implementation AsteriaController {
    std::unique_ptr<Session> _state;
    AsteriaPanel *_panel;
    std::shared_ptr<std::atomic_bool> _token;
    std::shared_ptr<Output> _preview;
    NSMutableArray<NSEvent*> *_waiting;
    BOOL _requested, _direct, _privateOnce, _marked, _literal, _debouncing, _flushing;
    NSUInteger _trimCommit, _privateKeyCount, _leftLimit;
    BOOL _privateReplay, _palettesHidden;
    NSString *_status;
    RecentPhrases _recent;
    BOOL _tabPending, _tabList;
    AsteriaProofreader *_proof;
}
- (id)initWithServer:(IMKServer *)server delegate:(id)delegate client:(id)inputClient {
    self=[super initWithServer:server delegate:delegate client:inputClient];
    if(self) {
        _state=std::make_unique<Session>(inputTables());
        _waiting=[NSMutableArray array];
        _leftLimit=96;
        _panel=[AsteriaPanel new];
        _proof=[AsteriaProofreader new];
        prepareMultiType();
        __weak AsteriaController *weakSelf=self;
        _panel.onChoose=^(NSUInteger index) {
            AsteriaController *controller=weakSelf;
            if(!controller || !controller->_state->converting()) return;
            controller->_state->choose(index);
            [controller commitComposition:controller.client];
        };
        _status=@"Asteria";
        if(enabled(@"AI") && !enabled(@"Private")) (void)backend();
    }
    return self;
}
- (NSUInteger)recognizedEvents:(id)sender {return NSEventMaskKeyDown;}
- (void)invalidateRequest {
    if(_token) {
        _token->store(true);
        if(!_debouncing && !_preview) backend()->cancel(*_token);
        _token.reset();
    }
    _tabPending=NO;
    _preview.reset();
    _debouncing=NO;
    _requested=NO;
}
- (void)resetSession {
    [self invalidateRequest];
    [_waiting removeAllObjects];
    _privateKeyCount=0;
    [_panel orderOut:nil];
    _state->reset();
    _privateOnce=NO; _marked=NO; _literal=NO; _tabList=NO;
}
- (void)activateServer:(id)sender {
    _palettesHidden=NO;
    [super activateServer:sender];
}
- (void)deactivateServer:(id)sender {
    if(_state) [self commitComposition:sender];
    [self hidePalettes];
    [super deactivateServer:sender];
}
- (void)inputControllerWillClose {
    [_proof cancel];
    if(_state) [self resetSession];
    [super inputControllerWillClose];
}
- (void)hidePalettes { [_proof cancel]; _palettesHidden=YES; [_panel orderOut:nil]; }
- (void)setValue:(id)value forTag:(long)tag client:(id)sender {
    if([value isKindOfClass:NSString.class] && [value hasPrefix:@"com.apple.inputmethod."]) {
        if(_state && !_state->empty()) [self commitComposition:sender];
        [_proof cancel];
        _direct=[value isEqualToString:@"com.apple.inputmethod.Roman"];
    }
    [super setValue:value forTag:tag client:sender];
}
- (BOOL)hasLive {
    return enabled(@"Live") && !_requested && !_state->converting() && _preview && !_preview->rows.empty();
}
- (NSString *)visibleString {
    if([self hasLive]) return ns(joined(_preview->rows[0]));
    return ns(_state->display());
}
- (id)composedString:(id)sender {
    return [[NSAttributedString alloc] initWithString:[self visibleString]];
}
- (NSAttributedString *)originalString:(id)sender {
    return [[NSAttributedString alloc] initWithString:ns(_state->reading())];
}
// After Return the application would normally receive Backspace itself.
// For events already consumed during asynchronous conversion, fold subsequent
// deletes into that commit. Never erase text preceding the composition.
- (void)replay:(NSArray<NSEvent*> *)events client:(id)sender {
    // The privacy setting can change while Return and the first keys of
    // the next composition are queued. Preserve the state at key-down.
    const NSUInteger protectedCount=_privateKeyCount;
    _privateKeyCount=0;
    BOOL outer=_privateReplay;
    for(NSUInteger i=0;i<events.count;++i) {
        _privateReplay=outer || i<protectedCount;
        NSEvent *e=events[i];
        if(!_requested && !_state->empty() &&
           inputTables().command(keyName(e),_state->converting(),enabled(@"Kotoeri"))=="Commit") {
            while(i+1<events.count && keyName(events[i+1])=="Backspace") {
                ++i;
                ++_trimCommit;
            }
        }
        BOOL handled=[self handleEvent:e client:sender];
        _trimCommit=0;
        if(!handled && (e.keyCode==kVK_Return || e.keyCode==kVK_ANSI_KeypadEnter))
            [sender insertText:@"\n" replacementRange:replacement()];
    }
    _privateReplay=outer;
}
- (void)commitComposition:(id)sender {
    if(!_state || _state->empty()) { [_panel orderOut:nil]; return; }
    BOOL fallback=_flushing || _requested;
    if (_requested && _waiting.count && !_flushing) {
        // A mode or application change can arrive before the AI result.
        // Preserve the buffered input in the originating client, never the next one.
        _flushing=YES;
        NSArray<NSEvent*> *events=[_waiting copy];
        [_waiting removeAllObjects];
        [self invalidateRequest];
        _state->convert({},false);
        [self replay:events client:sender];
        _flushing=NO;
        if(_state->empty()) {
            // Esc or an edit during the flush may have cleared the reading
            // without sending the empty marked string to the old client.
            if(_marked) [self drawState];
            return;
        }
    }
    auto& s=*_state;
    NSString *value=(s.converting() || [self hasLive])?[self visibleString]:ns(s.commitText());
    for(NSUInteger n=0;n<_trimCommit && value.length;++n) {
        NSRange last=[value rangeOfComposedCharacterSequenceAtIndex:value.length-1];
        value=[value substringToIndex:last.location];
    }
    if(!fallback && !_trimCommit && s.converting() && enabled(@"Learn") && enabled(@"AI") && !enabled(@"Private") && !_privateOnce && !_literal && !_tabList) {
        backend()->learn(s);
        _recent.remember(s.reading(),asText(value));
    }
    // Do not immediately read back private commits as the next query's
    // preceding text. Rebuild the context window with public commits only.
    _leftLimit=(_privateOnce || enabled(@"Private")) ? 0 : MIN(96,_leftLimit+value.length);
    [self resetSession];
    [sender insertText:value replacementRange:replacement()];
}
- (void)drawState {
    if(_flushing) return;
    auto& s=*_state;
    id<IMKTextInput> client=self.client;
    NSString *v=[self visibleString];
    if(!v.length && !_marked) { [_panel orderOut:nil]; return; }
    NSMutableAttributedString *text=[[NSMutableAttributedString alloc] initWithString:v];
    NSRange all=NSMakeRange(0,v.length);
    [text addAttribute:NSUnderlineStyleAttributeName value:@(NSUnderlineStyleSingle) range:all];
    NSUInteger pos=[self hasLive]?v.length:ns(s.display().substr(0,s.caret())).length;
    if(s.converting()) {
        NSRange r=NSMakeRange(pos,ns(s.segments[s.focus].value()).length);
        [text addAttribute:NSUnderlineStyleAttributeName value:@(NSUnderlineStyleThick) range:r];
        [text addAttribute:NSUnderlineColorAttributeName value:NSColor.systemBlueColor range:r];
        [text addAttribute:NSBackgroundColorAttributeName value:[NSColor.systemBlueColor colorWithAlphaComponent:0.13] range:r];
    }
    _marked=v.length>0;
    [client setMarkedText:text selectionRange:NSMakeRange(pos,0) replacementRange:replacement()];
    if(!s.converting() || _literal || _palettesHidden) { [_panel orderOut:nil]; return; }
    NSMutableArray *list=[NSMutableArray array];
    for(auto& c:s.segments[s.focus].choices) [list addObject:ns(c)];
    [_panel present:list index:s.segments[s.focus].index label:_status rect:cursorRect(client,pos)];
}
- (BOOL)canShowPreview {
    return !_palettesHidden && !_flushing && _marked && !_privateOnce && !_waiting.count &&
           !_state->converting() && enabled(@"Preview") && !enabled(@"Live") &&
           !enabled(@"Private") && !IsSecureEventInputEnabled();
}
- (void)showPreview {
    if(![self canShowPreview]) return;
    // Use the very same response that Space consumes, including user entries.
    // The marked string is untouched until the user requests conversion.
    NSString *line=@"思考中...";
    if(_preview) {
        if(_preview->rows.empty()) { [_panel orderOut:nil]; return; }
        line=ns(joined(_preview->rows.front()));
    }
    [_panel preview:line waiting:!_preview rect:cursorRect(self.client,[self visibleString].length)];
}
- (void)applyPreview {
    if(!_requested || !_preview || _state->empty()) return;
    auto results=_preview;
    _tabList=_tabPending;
    [self invalidateRequest];
    auto& s=*_state;
    s.convert(results->rows,enabled(@"Smart"));
    _literal=NO;
    _status=_tabList ? @"候補と続き" : results->ranked ? (backend()->lightweight()?@"Asteria  ·  軽量":backend()->gpu()?@"Asteria  ·  Metal":@"Asteria  ·  CPU"):
            (results->rows.empty()?@"Asteria  ·  読みのみ":@"Asteria  ·  辞書");
    NSArray<NSEvent*> *events=[_waiting copy];
    [_waiting removeAllObjects];
    [self drawState];
    if(s.segments.size()>1) {
        _token=std::make_shared<std::atomic_bool>(false);
        [self refineSegment:s.focus replace:NO];
    }
    [self replay:events client:self.client];
}
- (void)startTab {
    auto& s=*_state;
    auto normal=_preview;
    bool seen=normal && !normal->rows.empty() && !_palettesHidden &&
              ([_panel isVisible] || [self hasLive]) && !s.englishSpace();
    auto query=s.query(enabled(@"AI"),(int)[prefs() integerForKey:@"Effort"]);
    auto raw=s.raw;
    auto reading=s.reading();
    auto recent=enabled(@"Learn") ? _recent.lookup(reading) : vector<Text>{};
    [self invalidateRequest];
    _requested=YES; _tabPending=YES;
    auto token=std::make_shared<std::atomic_bool>(false);
    _token=token;
    [_panel preview:@"生成中..." waiting:YES rect:cursorRect(self.client,[self visibleString].length)];
    __weak AsteriaController *weakSelf=self;
    dispatch_async(engineQueue(),^{
        if(token->load()) return;
        auto engine=backend();
        auto result=std::make_shared<Output>();
        if(normal) *result=*normal;
        else {
            *result=engine->run(query,*token);
            if(!token->load()) addUserEntries(result->rows,reading);
        }
        if(token->load()) return;
        result->rows=tabRows(result->rows,reading,raw,recent,engine->predict(reading),seen);
        dispatch_async(dispatch_get_main_queue(),^{
            AsteriaController *ctl=weakSelf;
            if(!ctl || token->load() || ctl->_token!=token) return;
            if(IsSecureEventInputEnabled() || enabled(@"Private")) { [ctl resetSession]; return; }
            ctl->_preview=result;
            [ctl applyPreview];
        });
    });
}
- (void)startConversion:(BOOL)explicitRequest {
    if(_state->empty() || _state->converting()) return;
    if(_flushing) { [self invalidateRequest]; _state->convert({},false); return; }
    if(explicitRequest) {
        if(_debouncing) [self invalidateRequest];
        _requested=YES;
        if(_preview) { [self applyPreview]; return; }
        if(_token) return;
    }
    const bool privateMode=_privateOnce || enabled(@"Private");
    Query query=_state->query(!privateMode && enabled(@"AI"),(int)[prefs() integerForKey:@"Effort"]);
    if(privateMode) { query.left.clear(); query.following.clear(); }
    auto token=std::make_shared<std::atomic_bool>(false);
    _token=token;
    __weak AsteriaController *weakSelf=self;
    if([self canShowPreview]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,300*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            AsteriaController *ctl=weakSelf;
            if(!ctl || token->load() || ctl->_token!=token || ctl->_preview) return;
            [ctl showPreview];
        });
    }
    dispatch_async(engineQueue(),^{
        if(token->load()) return;
        auto output=std::make_shared<Output>(backend()->run(query,*token));
        if(!privateMode && !token->load()) addUserEntries(output->rows,query.reading);
        dispatch_async(dispatch_get_main_queue(),^{
            AsteriaController *ctl=weakSelf;
            if(!ctl || token->load() || ctl->_token!=token) return;
            ctl->_preview=output;
            if(IsSecureEventInputEnabled()) { [ctl resetSession]; return; }
            if(ctl->_requested) [ctl applyPreview];
            else if([ctl hasLive]) [ctl drawState];
            else [ctl showPreview];
        });
    });
}
- (void)afterEdit {
    [self invalidateRequest];
    _literal=NO; _tabList=NO;
    if(_state->empty()) {
        _privateOnce=NO;
        _state->left.clear();
        _state->following.clear();
    }
    [self drawState];
    if(_state->empty() || _state->cursor!=_state->raw.size() || _state->display()!=_state->reading()) return;
    if(_flushing || _privateOnce || _state->englishSpace() || enabled(@"Private") ||
       (!enabled(@"Preview") && !enabled(@"Live"))) return;
    // Wait briefly before speculative scoring. Space starts immediately.
    _debouncing=YES;
    auto token=std::make_shared<std::atomic_bool>(false);
    _token=token;
    __weak AsteriaController *weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,150*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        AsteriaController *ctl=weakSelf;
        if(!ctl || token->load() || ctl->_token!=token) return;
        ctl->_debouncing=NO;
        ctl->_token.reset();
        [ctl startConversion:ctl->_requested];
    });
}
- (void)refineSegment:(size_t)which replace:(BOOL)replace {
    auto& s=*_state;
    if(which>=s.segments.size()) return;
    auto& seg=s.segments[which];
    Query q{seg.reading,{},{},{},false,6};
    auto token=_token;
    __weak AsteriaController *weakSelf=self;
    dispatch_async(engineQueue(),^{
        if(!token || token->load()) return;
        auto result=std::make_shared<Output>(backend()->run(q,*token));
        dispatch_async(dispatch_get_main_queue(),^{
            AsteriaController *ctl=weakSelf;
            if(!ctl || token->load() || ctl->_token!=token) return;
            auto& session=*ctl->_state;
            if(which>=session.segments.size() || session.segments[which].reading!=q.reading) return;
            auto& part=session.segments[which];
            if(replace && part.index==0 && !result->rows.empty()) {
                Text top=joined(result->rows[0]);
                if(!top.empty()) { part.first=top; part.choices={top}; }
            }
            session.enrich(result->rows,which); session.addForms(which);
            [ctl drawState];
        });
    });
}
- (BOOL)handleEvent:(NSEvent *)e client:(id)sender {
    if(e.type!=NSEventTypeKeyDown || !_state) return NO;
    auto& s=*_state;
    if(IsSecureEventInputEnabled()) {
        [_proof cancel];
        if(!s.empty()) [self resetSession];
        return NO;
    }
    if([_proof handleEvent:e client:sender]) return YES;
    if(e.keyCode==kVK_JIS_Eisu || e.keyCode==kVK_JIS_Kana) {
        [self commitComposition:sender];
        _direct=e.keyCode==kVK_JIS_Eisu;
        [sender selectInputMode:_direct ? @"com.apple.inputmethod.Roman" : @"com.apple.inputmethod.Japanese"];
        return YES;
    }
    if(_direct) return NO;
    if(!_flushing) _palettesHidden=NO;
    if(e.modifierFlags & NSEventModifierFlagCommand) { [self commitComposition:sender]; return NO; }
    string key=keyName(e);
    bool koto=enabled(@"Kotoeri");
    string cmd=inputTables().command(key,s.converting() || _requested,koto);
    NSString *chars=e.characters;
    bool printable=!(e.modifierFlags & (NSEventModifierFlagOption|NSEventModifierFlagControl))
        && chars.length==1 && [chars characterAtIndex:0]>=33 && [chars characterAtIndex:0]<=126;
    if(_tabPending && !_waiting.count) {
        if(key=="Tab") return YES;
        if(key=="ESC" || key=="Ctrl g" || key=="Space" || printable || key=="Backspace") {
            [self invalidateRequest]; [self drawState];
            if(key=="ESC" || key=="Ctrl g") return YES;
            // The key arrived while Tab was pending, so its old command
            // (e.g. ConvertNext or Cancel) belongs to the candidate list.
            cmd=inputTables().command(key,false,koto);
        }
    }
    if(cmd=="ConvertWithoutHistory" && !s.empty() && !_waiting.count) {
        // F2 can arrive while Space is pending or after the candidate list
        // opened. Never commit a previously ranked result in that case.
        [self invalidateRequest];
        _privateOnce=YES;
        _literal=NO;
        s.left.clear(); s.following.clear();
        if(s.converting()) s.revert();
        s.disableMultiType();
        [self drawState]; [self startConversion:YES];
        return YES;
    }
    if(_requested) {
        if((key=="ESC" || key=="Ctrl g" || key=="Backspace") && !_waiting.count) {
            [self invalidateRequest]; [self drawState]; return YES;
        }
        if(printable || !cmd.empty()) {
            if(printable) [_panel orderOut:nil];
            [_waiting addObject:e];
            if(_privateReplay || enabled(@"Private")) _privateKeyCount=_waiting.count;
            return YES;
        }
        [self commitComposition:sender];return NO;
    }
    if(s.empty()) {
        if(key=="Space" || key=="Shift Space" || key=="Option Space") {
            [sender insertText:key=="Shift Space"?@" ":@"　" replacementRange:replacement()]; return YES;
        }
        if(!printable) return NO;
    } else {
        if(key=="Space" && s.englishSpace()) {
            NSString *value=ns(unicode(s.raw)+U" ");
            _leftLimit=(_privateOnce || enabled(@"Private"))?0:MIN(96,_leftLimit+value.length);
            [self resetSession];
            [sender insertText:value replacementRange:replacement()];
            return YES;
        }
        if(cmd=="Commit") { [self commitComposition:sender]; return YES; }
        if(cmd=="Cancel") {
            [self invalidateRequest]; _literal=NO;
            if(s.converting()) s.revert();
            else {s.reset(); _privateOnce=NO;}
            [self drawState]; return YES;
        }
        if(cmd=="InsertFullSpace" || key=="Shift Space") {
            if(!s.converting()){
                [self commitComposition:sender];
                [sender insertText:cmd=="InsertFullSpace"?@"　":@" " replacementRange:replacement()];
                return YES;
            }
        }
        if(cmd.rfind("DisplayAs",0)==0) {
            [self invalidateRequest];
            _literal=!s.converting() || _literal;
            s.format(cmd); [self drawState]; return YES;
        }
        if(s.converting()) {
            if(_literal && (key=="Space" || key=="Tab")) {
                _literal=NO; s.revert(); [self startConversion:YES];return YES;
            }
            if(printable && chars.length && [chars characterAtIndex:0]>='1' && [chars characterAtIndex:0]<='8' && !_literal) {
                size_t i=(s.segments[s.focus].index/8)*8+([chars characterAtIndex:0]-'1');
                if(i<s.segments[s.focus].choices.size()) {
                    s.choose(i);
                    if(s.segments.size()==1) [self commitComposition:sender];
                    else {s.select("SegmentFocusRight"); [self drawState];}
                } else NSBeep();
                return YES;
            }
            if(cmd=="SegmentWidthShrink" || cmd=="SegmentWidthExpand") {
                [self invalidateRequest];
                _literal=NO;
                const auto before=s.segments[s.focus].reading;
                s.resize(cmd=="SegmentWidthShrink"?-1:1);
                if(before!=s.segments[s.focus].reading) {
                    _token=std::make_shared<std::atomic_bool>(false);
                    [self refineSegment:s.focus replace:YES];
                    [self refineSegment:s.focus+1 replace:YES];
                }
                [self drawState];return YES;
            }
            if(!cmd.empty()) {
                _literal=NO;
                s.select(cmd);
                [self drawState];
                if(cmd.rfind("SegmentFocus",0)==0) {
                    if(!_token) _token=std::make_shared<std::atomic_bool>(false);
                    [self refineSegment:s.focus replace:NO];
                }
                return YES;
            }
            [self commitComposition:sender];
        } else if(key=="Tab" && !_privateOnce && !enabled(@"Private") && !_flushing) {
            [self startTab]; return YES;
        } else if(cmd=="Convert" || cmd=="PredictAndConvert") {
            [self startConversion:YES]; return YES;
        } else if(!cmd.empty()) {
            s.edit(cmd); [self afterEdit]; return YES;
        }
    }
    if(!printable) {
        if(!s.empty()) [self commitComposition:sender];
        return NO;
    }
    if(s.raw.size()>=512) [self commitComposition:sender];
    if(s.empty()) {
        _privateOnce=_privateReplay || enabled(@"Private");
        if(!_privateOnce) {
            readContext(s,sender,_leftLimit);
            if(enabled(@"MultiType") && detector) {
                s.multiType=detector.get();
                s.lettersFirst=!enabled(@"KanaFirst");
            }
        }
    }
    s.insert((char)[chars characterAtIndex:0],(uint64_t)(e.timestamp*1000));
    [self afterEdit];
    return YES;
}

- (void)asteriaCommand:(id)sender {
    NSMenuItem *item=[sender isKindOfClass:NSMenuItem.class]?sender:
        [(NSDictionary*)sender objectForKey:(NSString*)kIMKCommandMenuItemName];
    NSInteger tag=item.tag;
    [_proof cancel];
    if(tag==52) {
        if(_state && _state->empty() && enabled(@"AI") && !enabled(@"Private") && !IsSecureEventInputEnabled()) {
            if(![_proof begin:self engine:backend()]) NSBeep();
        }
        return;
    }
    if(tag==50) {
        if(![NSFileManager.defaultManager fileExistsAtPath:lexicon()])
            [@"# 読み（ひらがな）と表記をタブで区切り、1行に1語。保存すると次の変換から有効です。\n# とうきょう\t東京\n"
             writeToFile:lexicon() atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [NSWorkspace.sharedWorkspace openFile:lexicon() withApplication:@"TextEdit"];
        return;
    }
    if(tag==51) {
        [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:[resources() stringByAppendingPathComponent:@"Help.txt"]]];
        return;
    }
    if(tag==20 || tag==30 || tag==31) {
        if(tag==31 && !hasLight()) return;
        // Cancel on the old handle. Keep both the reading and any key-downs
        // already accepted for replay while its replacement starts.
        BOOL pending=_requested, tab=_tabPending;
        [self invalidateRequest];
        if(tag==20) [prefs() setBool:!enabled(@"AI") forKey:@"AI"];
        else [prefs() setBool:tag==31 forKey:@"Light"];
        (void)backend();
        if(_state && !_state->empty() && !_state->converting()) {
            if(tab) [self startTab];
            else if(pending) [self startConversion:YES];
            else [self afterEdit];
        }
        return;
    }
    if(tag==1 || tag==2) [prefs() setBool:tag==2 forKey:@"Kotoeri"];
    else if(tag>=11 && tag<=18) [prefs() setInteger:tag-10 forKey:@"Effort"];
    else {
        NSString *name=(@{@21:@"Live",@22:@"Learn",@23:@"Context",@24:@"Smart",@25:@"Private",@26:@"Preview",@27:@"MultiType",@28:@"KanaFirst",@29:@"IdleUnload"})[@(tag)];
        if(!name) return;
        [prefs() setBool:!enabled(name) forKey:name];
    }
    if(tag==29) backend()->idleUnload(enabled(@"IdleUnload")?300:0);
    if(tag==25 || tag==27) prepareMultiType();
    if(_state && !_state->empty()) {
        if(tag==25) {
            // Latch privacy across both toggle directions. Never reuse a preview
            // or a context captured before the transition.
            _privateOnce=YES;
            _state->left.clear();
            _state->following.clear();
            if(enabled(@"Private")) _privateKeyCount=_waiting.count;
            if(enabled(@"Private") && !_literal) {
                bool convert=_requested || _state->converting();
                [self invalidateRequest];
                if(_state->converting()) _state->revert();
                _state->disableMultiType();
                [self drawState];
                if(convert) [self startConversion:YES];
                else [self afterEdit];
            }
            return;
        }
        if(_requested) {
            if(tag==23 && !enabled(@"Context")) {
                BOOL tab=_tabPending;
                [self invalidateRequest];
                _state->left.clear(); _state->following.clear();
                if(tab) [self startTab];
                else [self startConversion:YES];
            }
            return;
        }
        if(enabled(@"Private") || !enabled(@"Context")) { _state->left.clear();_state->following.clear(); }
        if(!_state->converting() && !_requested) [self afterEdit];
    }
}
- (NSMenu *)menu {
    NSMenu *menu=[[NSMenu alloc] initWithTitle:@"Asteria"];
    menu.autoenablesItems=NO;
    auto add=[&](NSMenu *m,NSString *title,NSInteger tag,bool check=false) {
        NSMenuItem *item=[m addItemWithTitle:title action:@selector(asteriaCommand:) keyEquivalent:@""];
        item.tag=tag;item.state=check?NSControlStateValueOn:NSControlStateValueOff;
        item.target=self;
    };
    auto sub=[&](NSString *title){
        NSMenuItem *item=[menu addItemWithTitle:title action:NULL keyEquivalent:@""];
        NSMenu *m=[[NSMenu alloc] initWithTitle:title]; m.autoenablesItems=NO;item.submenu=m;
        return m;
    };
    NSString *label=@"辞書変換";
    if(enabled(@"AI") && !enabled(@"Private")) {
        int st=backend()->status(true);
        label=st==ASTERIA_ENGINE_STATUS_READY?(backend()->lightweight()?@"軽量  ·  Mitsume":backend()->gpu()?@"AI  ·  Metal":@"AI  ·  CPU"):
            (st==ASTERIA_ENGINE_STATUS_LOADING?@"AI を準備中":@"AI 読み込み失敗  ·  辞書変換");
    }
    [menu addItemWithTitle:[@"Asteria   " stringByAppendingString:label] action:NULL keyEquivalent:@""].enabled=NO;
    [menu addItem:NSMenuItem.separatorItem];
    NSMenu *keys=sub(@"キー操作");
    add(keys,@"Asteria 標準",1,!enabled(@"Kotoeri")); add(keys,@"ことえり風",2,enabled(@"Kotoeri"));
    add(menu,@"AI 変換",20,enabled(@"AI"));
    NSMenu *models=sub(@"AI モデル");
    bool useLight=enabled(@"Light") && hasLight();
    add(models,@"高精度",30,!useLight);
    add(models,@"軽量（Mitsume）",31,useLight);
    models.itemArray.lastObject.enabled=hasLight();
    add(models,@"5分間入力がなければ GPU メモリを解放",29,enabled(@"IdleUnload"));
    models.itemArray.lastObject.enabled=!useLight;
    NSMenu *languages=sub(@"MultiType");
    add(languages,@"日本語と英語を自動判別",27,enabled(@"MultiType"));
    add(languages,@"ひらがなで打ち始める",28,enabled(@"KanaFirst"));
    NSMenu *effort=sub(@"思考時間");
    menu.itemArray.lastObject.enabled=!useLight;
    for(int i=1;i<=8;++i) {
        NSString *hint=i==1?@"  速い":(i==6?@"  標準":(i==8?@"  じっくり":@""));
        add(effort,[NSString stringWithFormat:@"%d%@",i,hint],10+i,[prefs() integerForKey:@"Effort"]==i);
    }
    add(menu,@"ライブ変換",21,enabled(@"Live"));
    add(menu,@"入力中に変換候補を表示",26,enabled(@"Preview"));
    add(menu,@"候補が分かれる文節から選ぶ",24,enabled(@"Smart"));
    [menu addItem:NSMenuItem.separatorItem];
    add(menu,@"前後の文を参照",23,enabled(@"Context"));
    add(menu,@"選んだ候補を学習",22,enabled(@"Learn"));
    add(menu,@"プライベート入力（辞書のみ）",25,enabled(@"Private"));
    add(menu,@"選択した文の変換を校正",52);
    menu.itemArray.lastObject.enabled=enabled(@"AI") && !enabled(@"Private") && !useLight && _state && _state->empty();
    add(menu,@"ユーザ辞書を編集…",50);
    [menu addItem:NSMenuItem.separatorItem];
    add(menu,@"Asteria Mac の使い方",51);
    return menu;
}
@end

int main(int argc,const char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [prefs() registerDefaults:@{@"AI":@YES,@"Effort":@6,@"Context":@YES,@"Learn":@YES,
            @"Smart":@YES,@"Live":@NO,@"Preview":@YES,@"Kotoeri":@NO,@"Private":@NO}];
        NSBundle *bundle=NSBundle.mainBundle;
        NSString *connection=[bundle objectForInfoDictionaryKey:@"InputMethodConnectionName"];
        if(!connection || !bundle.bundleIdentifier) return 1;
        if(argc>1 && string(argv[1])=="--check") {
            return inputTables().rules.size()>200 && NSClassFromString([bundle objectForInfoDictionaryKey:@"InputMethodServerControllerClass"])==AsteriaController.class ? 0:1;
        }
        if(argc==2 && string(argv[1])=="--setup") return setup::activate();
        static IMKServer *server;
        server=[[IMKServer alloc] initWithName:connection bundleIdentifier:bundle.bundleIdentifier];
        if(!server) return 2;
        [NSApp run];
    }
    return 0;
}
