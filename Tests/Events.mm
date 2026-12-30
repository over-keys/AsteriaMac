// Only direct method calls, no keyboard monitoring, posting, or control of other apps.
#define main bundled_main
#include "../Sources/Controller.mm"
#undef main
#include <thread>
#include <execinfo.h>
#include <csignal>
#include <unistd.h>
static void report(int num) {
    void *frames[60];
    int count = backtrace(frames,60);
    backtrace_symbols_fd(frames, count, STDERR_FILENO);
    _exit(128+num);
}
#include <iostream>

static int learns=0;
static std::atomic<int> rankings{0};
namespace ast {
Engine::Engine(const string&,const string&,bool) {}
Engine::~Engine()=default;
bool Engine::gpu() const {return false;}
int Engine::status(bool) const {return ASTERIA_ENGINE_STATUS_READY;}
void Engine::cancel() const {}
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
- (NSRange)selectedRange {return NSMakeRange(0,0);}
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
    signal(SIGSEGV,report);
    signal(SIGABRT,report);
    signal(SIGBUS,report);
    @autoreleasepool {
        NSLog(@"Probe start");
        [NSApplication sharedApplication];
        [prefs() registerDefaults:@{@"AI":@YES,@"Learn":@YES,@"Effort":@6,@"Context":@NO,
            @"Smart":@YES,@"Live":@NO,@"Kotoeri":@NO,@"Private":@NO}];
        NSLog(@"Probe create server");
        IMKServer *server=[[IMKServer alloc] initWithName:@"org.asteriamac.Probe_Connection"
               bundleIdentifier:NSBundle.mainBundle.bundleIdentifier];
        NSLog(@"Probe create controller");
        ProbeClient *client=[ProbeClient new];
        AsteriaController *ctl=[[AsteriaController alloc] initWithServer:server delegate:nil client:client];
        NSLog(@"Probe controller created");
        if(!ctl || !server || !ctl.client) { NSLog(@"Controller init failed"); return 1; }
        auto event=[&](unsigned short code, NSString *text, NSEventModifierFlags f=0) {
            NSEvent *e=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:f
                       timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:0 context:nil characters:text
                       charactersIgnoringModifiers:text isARepeat:NO keyCode:code];
            NSLog(@"Probe key %@",text);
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
        type(); space(); enter();
        BOOL accepted=event(kVK_Delete,@"\177"); pump();
        NSLog(@"Return then Backspace during conversion: key consumed=%d committed=%@",(int)accepted,client.committed);
        if(accepted && [client.committed isEqualToString:@"日本語"])
            puts("::warning::Buffered Backspace did not reach the document after Return");
        int prior=learns;
        flip(25); type(); space(); pump(); enter();
        NSLog(@"Private mode throughout: learn calls = %d",learns-prior);
        if(learns!=prior) return 5;
        type(); space(); pump(); flip(25); enter();
        NSLog(@"Private off before commit: learn calls = %d",learns-prior);
        if(learns!=prior) puts("::warning::Private composition passed to learn after toggling privacy off");
        int previous=rankings.load();
        flip(25); type(); flip(25); pump();
        NSLog(@"Private off during typing: AI calls = %d",rankings.load()-previous);
        if(rankings.load()!=previous) puts("::warning::In-flight private reading submitted to the AI after toggle");
        NSLog(@"Controller probe complete");
        fflush(stdout);
        return 0;
    }
}
