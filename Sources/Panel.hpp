// SPDX-License-Identifier: AGPL-3.0-only
#import <Cocoa/Cocoa.h>
@interface AsteriaPanel : NSPanel
@property(copy) void (^onChoose)(NSUInteger);
- (void)present:(NSArray<NSString *> *)values index:(NSUInteger)selected
          label:(NSString *)label rect:(NSRect)cursor;
@end
