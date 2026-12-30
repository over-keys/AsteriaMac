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
#ifndef INSTALLED_DICTIONARY
#include <thread>
#include <iostream>

static int learns=0;
static std::atomic<int> rankings{0},contextReads{0};
namespace ast {
Engine::Engine(const string&,const string&,bool) {}
Engine::~Engine()=default;
bool Engine::gpu() const {return false;}
int Engine::status(bool) const {return ASTERIA_ENGINE_STATUS_READY;}
void Engine::cancel(const std::atomic_bool&) const {}
void Engine::learn(const Session&) const {++learns;}
Output Engine::run(const Query& q,const std::atomic_bool&,unsigned) const {
    std::this_thread::sleep_for(std::chrono::milliseconds(60));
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
            @"Smart":@YES,@"Live":@NO,@"Kotoeri":@YES,@"Private":@NO}];
        NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(70,70,480,180)
            styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        LocalTextView *field=[[LocalTextView alloc] initWithFrame:window.contentView.bounds];
        field.richText=NO;
        [window.contentView addSubview:field];
        [window makeKeyAndOrderFront:nil];
        [window makeFirstResponder:field];
        AsteriaController *ctl=[[AsteriaController alloc] initWithServer:nil delegate:nil client:field];
        for(int i=0;i<500 && backend().status(false)==ASTERIA_ENGINE_STATUS_LOADING;i++)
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
        return 0;
    }
}
#endif
#ifndef INSTALLED_DICTIONARY
@interface ProbeClient : NSObject
@property(copy) NSString *marked;
@property(copy) NSString *committed;
@property(copy) NSString *mode;
@end
@implementation ProbeClient
- (void)setMarkedText:(id)text selectionRange:(NSRange)selection replacementRange:(NSRange)replacement {
    self.marked=[text isKindOfClass:NSString.class] ? text : [text string];
}
- (void)insertText:(id)text replacementRange:(NSRange)replacement {
    NSString *s=[text isKindOfClass:NSString.class] ? text : [text string];
    self.committed=[self.committed stringByAppendingString:s];
    self.marked=@"";
}
- (void)selectInputMode:(NSString *)mode {self.mode=mode;}
- (NSString *)bundleIdentifier {return @"org.asteriamac.ProbeClient";}
- (NSRange)selectedRange {return NSMakeRange(3,0);}
- (NSAttributedString *)attributedSubstringFromRange:(NSRange)range {
    ++contextReads;
    return [[NSAttributedString alloc] initWithString:[@"非公開" substringWithRange:range]];
}
- (NSUInteger)length {return 0;}
- (NSDictionary *)attributesForCharacterIndex:(NSUInteger)pos lineHeightRectangle:(NSRect *)line {
    if(line) *line=NSMakeRect(180,300,1,18);
    return @{};
}
@end
static void pump(void) {
    NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:0.5];
    while(deadline.timeIntervalSinceNow>0)
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:deadline];
}
int main() {
    @autoreleasepool {
        NSLog(@"Probe start");
        [NSApplication sharedApplication];
        [prefs() registerDefaults:@{@"AI":@YES,@"Learn":@YES,@"Effort":@6,@"Context":@NO,
            @"Smart":@YES,@"Live":@NO,@"Kotoeri":@NO,@"Private":@NO}];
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
        NSLog(@"Controller probe complete");
        fflush(stdout);
        return 0;
    }
}

#endif
