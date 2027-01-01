// Only direct method calls, no keyboard monitoring, posting, or control of other apps.
#import <Cocoa/Cocoa.h>
#import <InputMethodKit/InputMethodKit.h>
// A plain in-memory client cannot stand in for the system IPC proxy expected by
// IMKInputController. Exercise Asteria's controller and real AppKit events with
// only the IMK base class, client, and inference backend replaced here.
@interface MemoryBase : NSObject
@property(nonatomic, strong) id client;
@end
@implementation MemoryBase
- (id)initWithServer:(IMKServer *)server delegate:(id)delegate client:(id)inputClient {
    if ((self=[super init])) self.client=inputClient;
    return self;
}
- (void)activateServer:(id)sender {}
- (void)deactivateServer:(id)sender {}
- (void)inputControllerWillClose {}
- (void)setValue:(id)value forTag:(long)tag client:(id)sender {}
@end
#define IMKInputController MemoryBase
#define main bundled_main
#include "../Sources/Controller.mm"
#undef main
#undef IMKInputController
static NSString *previewText(AsteriaPanel *panel) {
    if(panel.ignoresMouseEvents) {
        for(NSView *view in panel.contentView.subviews)
            if([view isKindOfClass:NSTextField.class]) return [(NSTextField *)view stringValue];
    }
    return nil;
}
#ifndef INSTALLED_DICTIONARY
#include <thread>
#include <iostream>

static int learns=0;
static std::atomic<int> rankings{0},contextReads{0};
static std::atomic_bool holdResult{false};
namespace ast {
static std::atomic<int> predictions{0},proofCalls{0};
MultiType::MultiType(const string&):handle(nullptr) {}
MultiType::~MultiType()=default;
vector<LanguageDetector::Piece> MultiType::split(const string&,const Text&,bool) const {return {};}
bool MultiType::japanese(const string&,const Text&) const {return true;}
bool MultiType::spaceEndsWord(const string&,const Text&) const {return false;}
Engine::Engine(const string&,const string&,bool,const string&) {}
void Engine::idleUnload(int) const {}
vector<Text> Engine::predict(const Text&) const { ++predictions; return {U"日本語入力"}; }
int Engine::proofread(const Text&,const Text&,const Text&,vector<Correction>& result) const {
    ++proofCalls;
    result={{0,2,U"昨日"}};
    return ASTERIA_ENGINE_OK;
}
Engine::~Engine()=default;
bool Engine::gpu() const {return false;}
int Engine::status(bool) const {return ASTERIA_ENGINE_STATUS_READY;}
void Engine::cancel(const std::atomic_bool&) const {}
void Engine::learn(const Session&) const {++learns;}
Output Engine::run(const Query& q,const std::atomic_bool& cancelled,unsigned) const {
    for(int i=0;i<600 && holdResult && !cancelled;++i)
        std::this_thread::sleep_for(std::chrono::milliseconds(5));
    std::this_thread::sleep_for(std::chrono::milliseconds(60));
    if(cancelled) return {};
    if(q.ai) ++rankings;
    Output o;
    o.fromDictionary=!q.ai;
    o.ranked=q.ai;
    o.rows={{{q.reading.size(),U"日本語"}},{{q.reading.size(),U"日本ご"}}};
    return o;
}
}
#else
// Same controller with an NSTextView and the actual installed dictionary engine.
// Bridge the IMK client's selectionRange argument to NSTextInputClient's
// selectedRange. System IPC handles this mapping in a normal input session.
@interface LocalTextView : NSTextView
@end
@implementation LocalTextView
- (void)setMarkedText:(id)value selectionRange:(NSRange)selection replacementRange:(NSRange)range {
    [super setMarkedText:value selectedRange:selection replacementRange:range];
}
- (NSDictionary *)attributesForCharacterIndex:(NSUInteger)i lineHeightRectangle:(NSRect *)line {
    *line=[self firstRectForCharacterRange:NSMakeRange(i,0) actualRange:NULL];
    return @{};
}
@end
int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [prefs() registerDefaults:@{@"AI":@NO,@"Learn":@NO,@"Effort":@6,@"Context":@NO,
            @"Smart":@YES,@"Live":@NO,@"Preview":@YES,@"Kotoeri":@YES,@"Private":@NO}];
        NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(70,70,480,180)
            styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        LocalTextView *field=[[LocalTextView alloc] initWithFrame:window.contentView.bounds];
        field.richText=NO;
        [window.contentView addSubview:field];
        [window makeKeyAndOrderFront:nil];
        [window makeFirstResponder:field];
        AsteriaController *ctl=[[AsteriaController alloc] initWithServer:nil delegate:nil client:field];
        for(int i=0;i<500 && backend()->status(false)==ASTERIA_ENGINE_STATUS_LOADING;i++)
            [NSThread sleepForTimeInterval:0.01];
        auto send=[&](unsigned short code,NSString *text,NSUInteger flags=0){
            NSEvent *event=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags
               timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber context:nil
               characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:code];
            [ctl handleEvent:event client:field];
        };
        auto type=[&]{
            unsigned short codes[]={kVK_ANSI_N,kVK_ANSI_I,kVK_ANSI_H,kVK_ANSI_O,kVK_ANSI_N,kVK_ANSI_G,kVK_ANSI_O};
            for(int i=0;i<7;i++) send(codes[i],[@"nihongo" substringWithRange:NSMakeRange(i,1)]);
        };
        type();
        NSLog(@"Dictionary NSTextView preedit=%@ marked=%d",field.string,(int)field.hasMarkedText);
        if(![field.string isEqualToString:@"にほんご"] || !field.hasMarkedText) return 1;
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1]];
        AsteriaPanel *panel=[ctl valueForKey:@"panel"];
        if(![previewText(panel) isEqualToString:@"日本語"] ||
           ![field.string isEqualToString:@"にほんご"] || !field.hasMarkedText) return 5;
        NSLog(@"Dictionary NSTextView preview=%@ marked=%@",previewText(panel),field.string);
        send(kVK_Space,@" ");
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1]];
        NSLog(@"Dictionary NSTextView converted=%@ marked=%d",field.string,(int)field.hasMarkedText);
        send(kVK_Return,@"\r");
        NSLog(@"Dictionary NSTextView committed=%@ marked=%d",field.string,(int)field.hasMarkedText);
        if(![field.string isEqualToString:@"日本語"] || field.hasMarkedText) return 2;
        [field setString:@""];
        type(); send(kVK_ANSI_K,@"k",NSEventModifierFlagControl);
        send(kVK_ANSI_M,@"m",NSEventModifierFlagControl);
        NSLog(@"Dictionary NSTextView Ctrl-K Ctrl-M=%@ marked=%d",field.string,(int)field.hasMarkedText);
        if(![field.string isEqualToString:@"ニホンゴ"] || field.hasMarkedText) return 3;
        [field setString:@""];
        type(); send(kVK_Space,@" "); send(kVK_Return,@"\r"); send(kVK_Delete,@"\177");
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1]];
        NSLog(@"Dictionary NSTextView Return then Backspace=%@ marked=%d",field.string,(int)field.hasMarkedText);
        if(![field.string isEqualToString:@"日本"] || field.hasMarkedText) return 4;
        if([NSFileManager.defaultManager fileExistsAtPath:[dataDirectory() stringByAppendingPathComponent:@"mitsume/lexicon.dict"]]) {
            auto menuItem=[&](NSInteger tag)->NSMenuItem *{
                for(NSMenuItem *parent in [ctl menu].itemArray) {
                    if(parent.tag==tag) return parent;
                    NSMenuItem *option=[parent.submenu itemWithTag:tag];
                    if(option) return option;
                }
                return nil;
            };
            auto click=[&](NSInteger tag) {
                NSMenuItem *item=menuItem(tag);
                if(!item || !item.enabled) return false;
                [ctl asteriaCommand:@{(NSString *)kIMKCommandMenuItemName:item}];
                return true;
            };
            if(!hasLight() || !click(31) || !click(20)) return 70;
            for(NSInteger tag:{31,30}) {
                if(tag==30 && !click(tag)) return 71;
                auto service=backend();
                if(service->lightweight()!=(tag==31) || menuItem(tag).state!=NSControlStateValueOn) return 72;
                for(int i=0;i<1800 && service->status(true)==ASTERIA_ENGINE_STATUS_LOADING;++i)
                    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
                if(service->status(true)!=ASTERIA_ENGINE_STATUS_READY) return 73;
                std::atomic_bool cancel{false};
                auto output=service->run({U"にほんご",U"",U"",{},true,6},cancel,30000);
                if(output.rows.empty() || !output.ranked || output.fromDictionary || joined(output.rows[0])!=U"日本語") return 74;
                NSLog(@"Installed model switch %@ first=%@",menuItem(tag).title,ns(joined(output.rows[0])));
            }
            if(!click(20)) return 75;
        }
        return 0;
    }
}
#endif
#ifndef INSTALLED_DICTIONARY
@interface ProbeClient : NSObject
@property(copy) NSString *marked;
@property(copy) NSString *committed;
@property(copy) NSString *mode;
@property(copy) NSString *selection;
@end
@implementation ProbeClient
- (void)setMarkedText:(id)text selectionRange:(NSRange)selection replacementRange:(NSRange)replacement {
    self.marked=[text isKindOfClass:NSString.class] ? text : [text string];
}
- (void)insertText:(id)text replacementRange:(NSRange)replacement {
    NSString *s=[text isKindOfClass:NSString.class] ? text : [text string];
    if(self.selection && NSEqualRanges(replacement,NSMakeRange(0,self.selection.length))) {
        self.selection=s; return;
    }
    self.committed=[self.committed stringByAppendingString:s];
    self.marked=@"";
}
- (void)selectInputMode:(NSString *)mode {self.mode=mode;}
- (NSString *)bundleIdentifier {return @"org.asteriamac.ProbeClient";}
- (NSRange)selectedRange {return self.selection?NSMakeRange(0,self.selection.length):NSMakeRange(3,0);}
- (NSAttributedString *)attributedSubstringFromRange:(NSRange)range {
    if(self.selection) return [[NSAttributedString alloc] initWithString:[self.selection substringWithRange:range]];
    ++contextReads;
    return [[NSAttributedString alloc] initWithString:[@"非公開" substringWithRange:range]];
}
- (NSUInteger)length {return 0;}
- (NSDictionary *)attributesForCharacterIndex:(NSUInteger)pos lineHeightRectangle:(NSRect *)line {
    if(line) *line=NSMakeRect(180,300,1,18);
    return @{};
}
@end
static void pump(NSTimeInterval duration=0.5) {
    NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:duration];
    while(deadline.timeIntervalSinceNow>0)
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:deadline];
}
int main() {
    @autoreleasepool {
        NSLog(@"Probe start");
        [NSApplication sharedApplication];
        [prefs() registerDefaults:@{@"AI":@YES,@"Learn":@YES,@"Effort":@6,@"Context":@NO,
            @"Smart":@YES,@"Live":@NO,@"Preview":@YES,@"Kotoeri":@NO,@"Private":@NO}];
        ProbeClient *client=[ProbeClient new];
        AsteriaController *ctl=[[AsteriaController alloc] initWithServer:nil delegate:nil client:client];
        NSLog(@"Probe controller created");
        if(!ctl || !ctl.client) { NSLog(@"Controller init failed"); return 1; }
        auto event=[&](unsigned short code, NSString *text, NSEventModifierFlags f=0) {
            NSEvent *e=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:f
                       timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:0 context:nil characters:text
                       charactersIgnoringModifiers:text isARepeat:NO keyCode:code];
            return [ctl handleEvent:e client:client];
        };
        auto type=[&] {
            client.committed=@"";
            for (char c : string("nihongo")) event(kVK_ANSI_A,[NSString stringWithFormat:@"%c",c]);
            NSLog(@"Preedit = %@",client.marked);
        };
        auto flip=[&](NSInteger tag) {
            NSMenuItem *item=[[NSMenuItem alloc] initWithTitle:@"Test" action:NULL keyEquivalent:@""];
            item.tag=tag;
            [ctl asteriaCommand:@{(NSString *)kIMKCommandMenuItemName:item}];
        };
        auto enter=[&]{return event(kVK_Return,@"\r");};
        auto space=[&]{return event(kVK_Space,@" ");};
        type(); space(); enter(); pump();
        NSLog(@"Early Return committed = %@",client.committed);
        if(![client.committed isEqualToString:@"日本語"]) return 2;
        flip(2);
        type(); event(kVK_ANSI_K,@"k",NSEventModifierFlagControl);
        event(kVK_ANSI_M,@"m",NSEventModifierFlagControl);
        NSLog(@"Kotoeri Ctrl-K then Ctrl-M = %@",client.committed);
        if(![client.committed isEqualToString:@"ニホンゴ"]) return 3;
        type(); space(); pump(); event(kVK_ANSI_N,@"n",NSEventModifierFlagControl); enter();
        NSLog(@"Kotoeri Ctrl-N then Return = %@",client.committed);
        if(![client.committed isEqualToString:@"日本ご"]) return 4;
        auto esc=[&]{return event(kVK_Escape,@"\033");};
        auto ctrl=[&](unsigned short code,NSString *letter){return event(code,letter,NSEventModifierFlagControl);};
        type(); space(); esc(); pump();
        if(![client.marked isEqualToString:@"にほんご"]) return 6;
        esc(); if(client.marked.length || client.committed.length) return 7;
        NSLog(@"Cancel during lookup and cancel reading passed");
        type(); space(); enter(); event(kVK_ANSI_K,@"k"); event(kVK_ANSI_A,@"a"); pump();
        if(![client.committed isEqualToString:@"日本語"] || ![client.marked isEqualToString:@"か"]) return 8;
        NSLog(@"Pending Return followed by typing passed");
        esc();
        type(); space(); pump();
        ctrl(kVK_ANSI_I,@"i"); ctrl(kVK_ANSI_K,@"k");
        if(![client.marked isEqualToString:@"ニホンご"]) return 9;
        ctrl(kVK_ANSI_O,@"o"); ctrl(kVK_ANSI_K,@"k");
        if(![client.marked isEqualToString:@"ニホンゴ"]) return 10;
        NSLog(@"Kotoeri Ctrl-I and Ctrl-O segment adjustments passed");
        esc(); esc();
        type(); space(); pump(); ctrl(kVK_ANSI_N,@"n"); ctrl(kVK_ANSI_P,@"p"); enter();
        if(![client.committed isEqualToString:@"日本語"]) return 11;
        NSLog(@"Kotoeri Ctrl-N and Ctrl-P candidate cycle passed");
        event(kVK_JIS_Eisu,@"");
        if(![client.mode isEqualToString:@"com.apple.inputmethod.Roman"] || event(kVK_ANSI_A,@"a")) return 12;
        event(kVK_JIS_Kana,@"");
        if(![client.mode isEqualToString:@"com.apple.inputmethod.Japanese"]) return 13;
        NSLog(@"JIS mode dispatch passed");
        int f2learn=learns, f2rank=rankings.load();
        type(); event(kVK_F2,@""); pump(); enter();
        if(learns!=f2learn || rankings.load()!=f2rank) return 14;
        NSLog(@"Immediate F2 uses only the dictionary and does not learn");
        type(); space(); enter();
        BOOL accepted=event(kVK_Delete,@"\177"); pump();
        NSLog(@"Return then Backspace during conversion: key consumed=%d committed=%@",(int)accepted,client.committed);
        if(!accepted || ![client.committed isEqualToString:@"日本"]) return 15;
        type(); space(); enter(); event(kVK_Delete,@"\177"); event(kVK_Delete,@"\177"); pump();
        if(![client.committed isEqualToString:@"日"]) return 16;
        int prior=learns;
        flip(25); type(); space(); pump(); enter();
        NSLog(@"Private mode throughout: learn calls = %d",learns-prior);
        if(learns!=prior) return 5;
        type(); space(); pump(); flip(25); enter();
        NSLog(@"Private off before commit: learn calls = %d",learns-prior);
        if(learns!=prior) return 17;
        int previous=rankings.load();
        flip(25); type(); flip(25); pump();
        NSLog(@"Private off during typing: AI calls = %d",rankings.load()-previous);
        if(rankings.load()!=previous) return 18;
        space(); pump(); enter();
        if(rankings.load()!=previous || learns!=prior) return 19;
        type(); space(); pump(); enter();
        if(rankings.load()!=previous+1 || learns!=prior+1) return 20;
        type(); flip(25); flip(25); space(); pump(); enter();
        if(rankings.load()!=previous+1 || learns!=prior+1) return 21;
        NSLog(@"Privacy retained through toggles and cleared for the next composition");
        prior=learns;
        previous=rankings;
        flip(23); flip(25);
        type(); space(); enter();
        event(kVK_ANSI_A,@"a"); flip(25); pump();
        if(![client.marked isEqualToString:@"あ"]) return 22;
        space(); pump(); enter();
        if(learns!=prior || rankings.load()!=previous || contextReads.load()!=0) return 23;
        type(); space(); pump(); enter();
        if(rankings.load()!=previous+1 || learns!=prior+1 || contextReads.load()!=0) return 24;
        type(); esc();
        if(contextReads.load()!=1) return 25;
        NSLog(@"Buffered private keys and next-query context isolation passed");
        flip(23);
        AsteriaPanel *panel=[ctl valueForKey:@"panel"];
        previous=rankings;
        type(); pump();
        if(![previewText(panel) isEqualToString:@"日本語"] || ![client.marked isEqualToString:@"にほんご"]) return 30;
        space();
        if(![client.marked isEqualToString:@"日本語"] || panel.ignoresMouseEvents) return 31;
        enter();
        if(![client.committed isEqualToString:@"日本語"] || rankings.load()!=previous+1) return 32;
        type(); pump(); event(kVK_ANSI_A,@"a");
        if(panel.isVisible) return 33;
        esc();
        previous=rankings;
        flip(26); type(); pump();
        if(panel.isVisible || rankings.load()!=previous) return 34;
        space(); enter(); pump();
        if(![client.committed isEqualToString:@"日本語"]) return 35;
        flip(26); flip(21); type(); pump();
        if(panel.isVisible || ![client.marked isEqualToString:@"日本語"]) return 36;
        esc(); flip(21);
        flip(25); type(); pump();
        if(panel.isVisible || ![client.marked isEqualToString:@"にほんご"]) return 37;
        esc(); flip(25);
        NSLog(@"Preview matches Space and respects edit, disable, live and private modes");
        holdResult=true;
        type(); pump(0.85);
        if(![previewText(panel) isEqualToString:@"思考中..."]) return 38;
        space(); esc(); holdResult=false; pump();
        if(panel.isVisible || ![client.marked isEqualToString:@"にほんご"]) return 39;
        esc();
        type(); [ctl hidePalettes]; pump();
        if(panel.isVisible) return 40;
        esc();
        prior=learns;
        type(); space(); event(kVK_F2,@""); enter(); pump();
        if(learns!=prior || ![client.committed isEqualToString:@"日本語"]) return 41;
        type(); space(); pump(); event(kVK_F2,@""); enter(); pump();
        if(learns!=prior || ![client.committed isEqualToString:@"日本語"]) return 42;
        NSLog(@"Slow result cancellation, hidden palettes and F2 during conversion passed");
        type(); space(); enter(); event(kVK_ANSI_A,@"a"); enter(); event(kVK_Delete,@"\177"); pump();
        if(![client.committed isEqualToString:@"日本語"] || client.marked.length) return 43;
        type(); space(); enter(); type(); space(); enter(); event(kVK_Delete,@"\177"); pump(0.8);
        if(![client.committed isEqualToString:@"日本語日本"] || client.marked.length) return 44;
        prior=learns;
        type(); space(); enter(); event(kVK_ANSI_A,@"a"); [ctl deactivateServer:client]; pump();
        if(![client.committed isEqualToString:@"にほんごあ"] || client.marked.length ||
           learns!=prior || panel.isVisible) return 45;
        [ctl activateServer:client];
        type(); event(kVK_LeftArrow,@""); [ctl deactivateServer:client]; pump();
        if(![client.committed isEqualToString:@"にほんご"] || client.marked.length || panel.isVisible) return 46;
        [ctl activateServer:client];
        NSLog(@"Buffered commits, repeated edits and focus-loss fallback passed");
        auto tab=[&]{return event(kVK_Tab,@"\t");};
        if(predictions.load()!=0) return 50;
        prior=learns;
        type(); tab(); pump();
        if(![client.marked isEqualToString:@"日本語"] || predictions.load()!=1) return 51;
        event(kVK_ANSI_3,@"3");
        if(![client.committed isEqualToString:@"日本語入力"] || learns!=prior) return 52;
        type(); pump(); tab(); pump();
        if(![client.marked isEqualToString:@"日本ご"]) return 53;
        esc(); esc();
        type(); tab(); esc(); pump();
        if(![client.marked isEqualToString:@"にほんご"] || panel.isVisible) return 54;
        esc(); type(); tab(); space(); enter(); pump();
        if(![client.committed isEqualToString:@"日本語"]) return 55;
        type(); tab(); event(kVK_Delete,@"\177");
        // Deleting "go" leaves "nihon". The pending n can still become
        // na/ni/etc., and only resolves to ん once the reading is confirmed.
        if(![client.marked isEqualToString:@"にほn"]) return 58;
        enter();
        if(![client.committed isEqualToString:@"にほん"]) return 59;
        type(); tab(); event(kVK_ANSI_A,@"a");
        if(![client.marked isEqualToString:@"にほんごあ"]) return 56;
        esc(); flip(25);
        previous=predictions;
        type(); tab(); pump(); enter();
        if(predictions!=previous) return 57;
        flip(25);
        NSLog(@"Tab order, on-demand prediction, cancellation, privacy and learning guards passed");
        client.selection=@"機能は雨だった。";
        flip(52); pump(1.4);
        if(!proofCalls.load()) return 60;
        esc();
        if(![client.selection isEqualToString:@"機能は雨だった。"]) return 61;
        flip(52); pump(); space();
        if(![client.selection isEqualToString:@"昨日は雨だった。"]) return 62;
        client.selection=@"機能は雨だった。";
        flip(52); pump(); client.selection=@"本文は違います。"; space();
        if(![client.selection isEqualToString:@"本文は違います。"]) return 63;
        previous=proofCalls; flip(25); flip(52); pump();
        if(proofCalls!=previous) return 64;
        flip(25);
        NSLog(@"Proofreading confirmation, cancellation, selection change and privacy guards passed");
        NSLog(@"Controller probe complete");
        fflush(stdout);
        return 0;
    }
}

#endif
