#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
static BOOL lookup(void) {
    NSDictionary *filter=@{(__bridge NSString *)kTISPropertyBundleID:@"org.asteriamac.inputmethod.Asteria"};
    NSArray *items=CFBridgingRelease(TISCreateInputSourceList((__bridge CFDictionaryRef)filter,true));
    BOOL kana=NO,roman=NO;
    for (id item in items) {
        TISInputSourceRef input=(__bridge TISInputSourceRef)item;
        NSString *name=(__bridge NSString *)TISGetInputSourceProperty(input,kTISPropertyInputSourceID);
        NSString *mode=(__bridge NSString *)TISGetInputSourceProperty(input,kTISPropertyInputModeID);
        NSLog(@"Detected %@, mode %@",name,mode);
        kana |= [mode isEqualToString:@"com.apple.inputmethod.Japanese"];
        roman |= [mode isEqualToString:@"com.apple.inputmethod.Roman"];
    }
    return kana && roman;
}
// Runs only on a disposable GitHub-hosted Mac. Deliver synthetic events directly
// to this test's NSTextView. Never post events to the global event stream.
static void pump(NSTimeInterval interval) {
    NSDate *end=[NSDate dateWithTimeIntervalSinceNow:interval];
    while(end.timeIntervalSinceNow>0) {
        NSEvent *e=[NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end inMode:NSDefaultRunLoopMode dequeue:YES];
        if(e) [NSApp sendEvent:e];
    }
}
static NSString *sourceID(void) {
    TISInputSourceRef source=TISCopyCurrentKeyboardInputSource();
    if(!source) return @"";
    NSString *value=(__bridge NSString *)TISGetInputSourceProperty(source,kTISPropertyInputSourceID);
    CFRelease(source);
    return value;
}
static void press(NSTextView *view, unsigned short code,NSString *s,NSUInteger flags) {
    NSString *chars=s;
    if(flags==NSEventModifierFlagControl) chars=[NSString stringWithFormat:@"%C",(unichar)([s characterAtIndex:0]&31)];
    NSEvent *event=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:view.window.windowNumber context:nil
        characters:chars charactersIgnoringModifiers:s isARepeat:NO keyCode:code];
    [view keyDown:event];
    pump(0.06);
}
static void nihongo(NSTextView *v) {
    unsigned short codes[]={kVK_ANSI_N,kVK_ANSI_I,kVK_ANSI_H,kVK_ANSI_O,kVK_ANSI_N,kVK_ANSI_G,kVK_ANSI_O};
    for(int i=0;i<7;i++)
        press(v,codes[i],[@"nihongo" substringWithRange:NSMakeRange(i,1)],0);
    NSLog(@"Text view preedit=%@ hasMarkedText=%d",v.string,(int)v.hasMarkedText);
}
static int exercise(void) {
    if(![NSProcessInfo.processInfo.environment[@"RUNNER_ENVIRONMENT"] isEqualToString:@"github-hosted"]) return 9;
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    [NSApp finishLaunching];
    NSWindow *w=[[NSWindow alloc] initWithContentRect:NSMakeRect(60,60,480,180)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    NSTextView *v=[[NSTextView alloc] initWithFrame:w.contentView.bounds];
    v.richText=NO;
    [w.contentView addSubview:v];
    [w makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    [w makeFirstResponder:v];
    pump(1);
    NSLog(@"Active %d, key window %d, text focus %d",NSApp.active,w.keyWindow,w.firstResponder==v);
    TISInputSourceRef old=TISCopyCurrentKeyboardInputSource();
    NSString *wanted=@"org.asteriamac.inputmethod.Asteria.base";
    NSDictionary *filter=@{(__bridge NSString *)kTISPropertyBundleID:@"org.asteriamac.inputmethod.Asteria"};
    int rc=2;
    @try {
        for(NSString *sid in @[@"org.asteriamac.inputmethod.Asteria",wanted]) {
            NSDictionary *match=@{(__bridge NSString *)kTISPropertyInputSourceID:sid};
            NSArray *list=CFBridgingRelease(TISCreateInputSourceList((__bridge CFDictionaryRef)match,true));
            if(list.count==0) return 2;
            TISInputSourceRef src=(__bridge TISInputSourceRef)list.firstObject;
            if(![(__bridge NSNumber *)TISGetInputSourceProperty(src,kTISPropertyInputSourceIsEnabled) boolValue])
                NSLog(@"Enable %@ = %d",sid,(int)TISEnableInputSource(src));
            pump(3);
        }
        for(int i=0;i<3;i++) {
            NSArray *list=CFBridgingRelease(TISCreateInputSourceList((__bridge CFDictionaryRef)filter,true));
            for(id item in list) {
                TISInputSourceRef src=(__bridge TISInputSourceRef)item;
                NSLog(@"Source %@ enabled=%@ selectCapable=%@ selected=%@",
                    (__bridge id)TISGetInputSourceProperty(src,kTISPropertyInputSourceID),
                    (__bridge id)TISGetInputSourceProperty(src,kTISPropertyInputSourceIsEnabled),
                    (__bridge id)TISGetInputSourceProperty(src,kTISPropertyInputSourceIsSelectCapable),
                    (__bridge id)TISGetInputSourceProperty(src,kTISPropertyInputSourceIsSelected));
            }
            NSArray *available=CFBridgingRelease(TISCreateInputSourceList((__bridge CFDictionaryRef)filter,false));
            NSLog(@"Enabled list count %lu, System Settings running = %lu",(unsigned long)available.count,
                (unsigned long)[NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.systempreferences"].count);
            for(id item in available) {
                TISInputSourceRef src=(__bridge TISInputSourceRef)item;
                NSString *sid=(__bridge NSString *)TISGetInputSourceProperty(src,kTISPropertyInputSourceID);
                if([sid isEqualToString:wanted]) NSLog(@"Select Japanese = %d",(int)TISSelectInputSource(src));
            }
            pump(2);
            if([sourceID() isEqualToString:wanted]) break;
        }
        pump(1.5);
        NSLog(@"Active input source %@, input context %@",sourceID(),v.inputContext.selectedKeyboardInputSource);
        if(![sourceID() isEqualToString:wanted]) return 3;
        nihongo(v);
        BOOL marked=[v.string isEqualToString:@"にほんご"] && v.hasMarkedText;
        press(v,kVK_Space,@" ",0);
        pump(4);
        NSLog(@"Text view converted=%@ hasMarkedText=%d",v.string,(int)v.hasMarkedText);
        press(v,kVK_Return,@"\r",0);
        pump(0.4);
        BOOL committed=[v.string isEqualToString:@"日本語"] && !v.hasMarkedText;
        NSLog(@"Text view committed=%@ marked=%d verified=%d",v.string,(int)v.hasMarkedText,(int)committed);
        [v setString:@""];
        nihongo(v);
        press(v,kVK_ANSI_K,@"k",NSEventModifierFlagControl);
        press(v,kVK_ANSI_M,@"m",NSEventModifierFlagControl);
        pump(0.5);
        BOOL kotoeri=[v.string isEqualToString:@"ニホンゴ"] && !v.hasMarkedText;
        NSLog(@"Text view Ctrl-K Ctrl-M=%@ verified=%d",v.string,(int)kotoeri);
        rc=marked && committed && kotoeri ? 0 : 4;
    } @finally {
        if(old) { TISSelectInputSource(old); CFRelease(old); }
        [w orderOut:nil];
    }
    return rc;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        if (argc==3) return exercise();
        if (lookup()) { NSLog(@"Both input modes detected on launch"); return 0; }
        NSURL *url=[NSURL fileURLWithPath:@(argv[1])];
        OSStatus status=TISRegisterInputSource((__bridge CFURLRef)url);
        NSLog(@"TISRegisterInputSource returned %d", (int)status);
        for (int i=0;i<5;i++) {
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
            if(lookup()) { NSLog(@"Both modes detected after explicit registration"); return 0; }
        }
        return 1;
    }
}
