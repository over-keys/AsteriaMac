// SPDX-License-Identifier: AGPL-3.0-only
#pragma once
// Only invoked by an explicit --setup. Never change the user's active
// keyboard during ordinary IMK launch. TIS may open System Settings instead
// of enabling a third-party method immediately.
namespace setup {
static NSArray *sources(NSString *identifier) {
    NSDictionary *filter=@{(__bridge NSString *)kTISPropertyInputSourceID:identifier};
    return CFBridgingRelease(TISCreateInputSourceList((__bridge CFDictionaryRef)filter,true));
}
static bool property(id item,CFStringRef key) {
    return item && [(__bridge NSNumber *)TISGetInputSourceProperty((__bridge TISInputSourceRef)item,key) boolValue];
}
static void pump() {
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
}
static int activate() {
    NSBundle *bundle=NSBundle.mainBundle;
    NSString *parent=bundle.bundleIdentifier;
    NSString *mode=[parent stringByAppendingString:@".base"];
    if(!sources(parent).count) {
        OSStatus rc=TISRegisterInputSource((__bridge CFURLRef)bundle.bundleURL);
        for(int i=0;i<10 && !sources(parent).count;++i) pump();
        if(!sources(parent).count) {
            fprintf(stderr,"入力ソース未登録 (%d)。インストール後にログアウトし、再ログインしてください。\n",(int)rc);
            return 1;
        }
    }
    for(NSString *identifier in @[parent,mode]) {
        id item=sources(identifier).firstObject;
        if(!item) { fprintf(stderr,"入力モードが見つかりません。\n"); return 1; }
        if(property(item,kTISPropertyInputSourceIsEnabled)) continue;
        OSStatus rc=TISEnableInputSource((__bridge TISInputSourceRef)item);
        for(int i=0;i<15 && !property(sources(identifier).firstObject,kTISPropertyInputSourceIsEnabled);++i) pump();
        if(!property(sources(identifier).firstObject,kTISPropertyInputSourceIsEnabled)) {
            fprintf(stderr,"有効化待ち (%s, status=%d)。システム設定 → キーボード → テキスト入力 → 編集 → ＋ → 日本語 で Asteria Mac を追加し、入力メニューから選択してください。\n",
                    identifier.UTF8String,(int)rc);
            return rc==noErr ? 2 : 1;
        }
    }
    id kana=sources(mode).firstObject;
    if(!property(kana,kTISPropertyInputSourceIsSelectCapable)) return 1;
    OSStatus rc=TISSelectInputSource((__bridge TISInputSourceRef)kana);
    for(int i=0;i<10 && !property(sources(mode).firstObject,kTISPropertyInputSourceIsSelected);++i) pump();
    if(rc!=noErr || !property(sources(mode).firstObject,kTISPropertyInputSourceIsSelected)) {
        fprintf(stderr,"日本語モードを選択できません (%d)。入力メニューで確認してください。\n",(int)rc);
        return 1;
    }
    puts("Asteria Mac の日本語モードを選択しました。");
    return 0;
}
} // namespace setup
