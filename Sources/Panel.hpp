// SPDX-License-Identifier: AGPL-3.0-only
#import <Cocoa/Cocoa.h>
@interface AsteriaPanel : NSPanel
@property(copy) void (^onChoose)(NSUInteger);
- (void)preview:(NSString *)value waiting:(BOOL)waiting rect:(NSRect)cursor;
- (void)present:(NSArray<NSString *> *)values index:(NSUInteger)selected
          label:(NSString *)label rect:(NSRect)cursor;
@end
