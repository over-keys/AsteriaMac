// SPDX-License-Identifier: AGPL-3.0-only
#import "Panel.hpp"
#import <QuartzCore/QuartzCore.h>

@interface AsteriaRow : NSButton
@property BOOL chosen;
@end
@implementation AsteriaRow
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)drawRect:(NSRect)dirty {
    if (self.chosen || self.isHighlighted) {
        [NSGraphicsContext saveGraphicsState];
        [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:7 yRadius:7] addClip];
        NSGradient *gradient=[[NSGradient alloc] initWithStartingColor:
            [NSColor colorWithSRGBRed:0.35 green:0.53 blue:1 alpha:0.23]
            endingColor:[NSColor colorWithSRGBRed:0.94 green:0.37 blue:0.68 alpha:0.20]];
        [gradient drawInRect:self.bounds angle:0];
        [NSGraphicsContext restoreGraphicsState];
    }
    NSString *n=[NSString stringWithFormat:@"%ld",(long)(self.tag%8+1)];
    [n drawAtPoint:NSMakePoint(11,8) withAttributes:@{
        NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName:NSColor.secondaryLabelColor}];
    NSMutableParagraphStyle *p=[NSMutableParagraphStyle new];
    p.lineBreakMode=NSLineBreakByTruncatingTail;
    [self.title drawInRect:NSMakeRect(34,4,NSWidth(self.bounds)-42,23) withAttributes:@{
        NSFontAttributeName:[NSFont systemFontOfSize:16 weight:self.chosen?NSFontWeightMedium:NSFontWeightRegular],
        NSForegroundColorAttributeName:NSColor.labelColor, NSParagraphStyleAttributeName:p}];
}
@end
@implementation AsteriaPanel
- (instancetype)init {
    self=[super initWithContentRect:NSMakeRect(0,0,230,100)
        styleMask:(NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel)
        backing:NSBackingStoreBuffered defer:NO];
    if(self) {
        self.opaque=NO; self.backgroundColor=NSColor.clearColor; self.hasShadow=YES;
        self.level=NSPopUpMenuWindowLevel; self.hidesOnDeactivate=NO;
        self.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorFullScreenAuxiliary|NSWindowCollectionBehaviorTransient;
        self.releasedWhenClosed=NO;
    }
    return self;
}
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }
- (void)rowClicked:(NSButton *)button {if (self.onChoose) self.onChoose(button.tag);}
- (NSVisualEffectView *)surfaceForWidth:(CGFloat)w height:(CGFloat)h rect:(NSRect)cursor {
    NSScreen *screen=NSScreen.mainScreen;
    for(NSScreen *s in NSScreen.screens) if(NSPointInRect(cursor.origin,s.frame)) {screen=s;break;}
    if(!screen) { [self orderOut:nil]; return nil; }
    NSRect bounds=NSInsetRect(screen.visibleFrame,5,5);
    w=MIN(w,NSWidth(bounds));
    CGFloat x=MIN(MAX(NSMinX(bounds),NSMinX(cursor)),NSMaxX(bounds)-w);
    CGFloat y=NSMinY(cursor)-h-5;
    if(y<NSMinY(bounds)) y=NSMaxY(cursor)+5;
    y=MIN(MAX(y,NSMinY(bounds)),NSMaxY(bounds)-h);
    [self setFrame:NSMakeRect(x,y,w,h) display:NO];
    NSVisualEffectView *surface=[[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0,0,w,h)];
    surface.material=NSVisualEffectMaterialPopover;
    surface.state=NSVisualEffectStateActive;
    surface.wantsLayer=YES; surface.layer.cornerRadius=12; surface.layer.masksToBounds=YES;
    self.contentView=surface;
    return surface;
}
- (void)preview:(NSString *)value waiting:(BOOL)waiting rect:(NSRect)cursor {
    if(!value.length) { [self orderOut:nil]; return; }
    // Never intercept a click intended for the app below the text.
    self.ignoresMouseEvents=YES;
    NSTextField *line=[NSTextField labelWithString:value];
    line.font=[NSFont systemFontOfSize:15];
    line.textColor=waiting ? NSColor.secondaryLabelColor : NSColor.labelColor;
    line.maximumNumberOfLines=1;
    line.lineBreakMode=NSLineBreakByTruncatingTail;
    [line sizeToFit];
    CGFloat width=MIN(580,ceil(NSWidth(line.frame))+26);
    NSVisualEffectView *surface=[self surfaceForWidth:width height:34 rect:cursor];
    if(!surface) return;
    line.frame=NSMakeRect(12,6,NSWidth(surface.bounds)-24,22);
    [surface addSubview:line];
    [self orderFrontRegardless];
}
- (void)present:(NSArray<NSString *> *)values index:(NSUInteger)selected
          label:(NSString *)label rect:(NSRect)cursor {
    if (!values.count || selected>=values.count) { [self orderOut:nil]; return; }
    self.ignoresMouseEvents=NO;
    NSUInteger start=(selected/8)*8, count=MIN(8,values.count-start);
    CGFloat w=236,h=30*count+38;
    for(NSString *s in values)
        w=MAX(w,60+ceil([s sizeWithAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:16]}].width));
    NSVisualEffectView *surface=[self surfaceForWidth:MIN(460,w) height:h rect:cursor];
    if(!surface) return;
    w=NSWidth(surface.bounds);
    for(NSUInteger i=0;i<count;++i) {
        AsteriaRow *row=[[AsteriaRow alloc] initWithFrame:NSMakeRect(6,h-7-30*(i+1),w-12,30)];
        row.bordered=NO; row.title=values[start+i]; row.tag=(NSInteger)(start+i);
        row.toolTip=row.title; row.chosen=start+i==selected;
        row.target=self; row.action=@selector(rowClicked:);
        [surface addSubview:row];
    }
    NSTextField *footer=[NSTextField labelWithString:
        [NSString stringWithFormat:@"%@     %lu / %lu",label,(unsigned long)(selected+1),(unsigned long)values.count]];
    footer.font=[NSFont systemFontOfSize:11 weight:NSFontWeightMedium];
    footer.textColor=NSColor.secondaryLabelColor; footer.frame=NSMakeRect(15,7,w-30,16);
    [surface addSubview:footer];
    [self orderFrontRegardless];
}
@end
