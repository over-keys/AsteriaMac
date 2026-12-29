// Menu bar template glyphs for the Japanese and Roman input modes.
#import <AppKit/AppKit.h>
int main(int argc, const char **argv) {
    @autoreleasepool {
        if(argc!=2) return 1;
        NSString *dir=[NSString stringWithUTF8String:argv[1]];
        NSDictionary *modes=@{@"hiragana":@"あ",@"direct":@"A"};
        for(NSString *name in modes) {
            NSImage *icon=[[NSImage alloc] initWithSize:NSMakeSize(18,18)];
            for(int scale=1;scale<=2;++scale) {
                NSBitmapImageRep *rep=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                    pixelsWide:18*scale pixelsHigh:18*scale bitsPerSample:8 samplesPerPixel:4
                    hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
                [NSGraphicsContext saveGraphicsState];
                [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
                NSAffineTransform *x=[NSAffineTransform transform];[x scaleBy:scale];[x concat];
                NSString *glyph=modes[name];
                NSDictionary *style=@{NSFontAttributeName:[NSFont systemFontOfSize:13 weight:NSFontWeightBold],
                                      NSForegroundColorAttributeName:NSColor.blackColor};
                NSSize size=[glyph sizeWithAttributes:style];
                [glyph drawAtPoint:NSMakePoint((18-size.width)/2,(18-size.height)/2) withAttributes:style];
                [NSGraphicsContext restoreGraphicsState];
                rep.size=NSMakeSize(18,18);[icon addRepresentation:rep];
            }
            if(![icon.TIFFRepresentation writeToFile:[dir stringByAppendingPathComponent:[name stringByAppendingString:@".tiff"]] atomically:YES]) return 2;
        }
    }
    return 0;
}
