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
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        [NSApplication sharedApplication];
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
