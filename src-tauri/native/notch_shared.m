#import <ImageIO/ImageIO.h>
#import "notch_shared.h"

static NSColor *dnAdaptive(NSColor *dark, NSColor *light) {
    return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
        NSString *match = [appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]];
        return [match isEqual:NSAppearanceNameAqua] ? light : dark;
    }];
}
NSColor *dnInk(CGFloat alpha) { return dnAdaptive([NSColor colorWithWhite:1 alpha:alpha], [NSColor colorWithWhite:0 alpha:alpha]); }
NSColor *dnErrorInk(void) {
    return dnAdaptive([NSColor colorWithRed:1 green:.66 blue:.55 alpha:1], [NSColor colorWithRed:.72 green:.16 blue:.08 alpha:1]);
}
NSColor *dnLiftedInk(void) { return dnAdaptive([NSColor colorWithWhite:.2 alpha:1], [NSColor colorWithWhite:1 alpha:1]); }
CGColorRef dnLayerInk(NSView *view, NSColor *color) {
    __block CGColorRef resolved = NULL;
    [view.effectiveAppearance performAsCurrentDrawingAppearance:^{ resolved = CGColorRetain(color.CGColor); }];
    return (CGColorRef)CFAutorelease(resolved);
}
CGImageRef dnCoverImage(NSString *artwork) {
    if (artwork.length >= 1500000 || !([artwork hasPrefix:@"data:image/png;base64,"]
        || [artwork hasPrefix:@"data:image/jpeg;base64,"] || [artwork hasPrefix:@"data:image/webp;base64,"])) return NULL;
    NSUInteger start = NSMaxRange([artwork rangeOfString:@","]);
    NSData *data = [[NSData alloc] initWithBase64EncodedString:[artwork substringFromIndex:start] options:0];
    if (!data.length) return NULL;
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!source) return NULL;
    NSDictionary *options = @{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @160,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (__bridge NSString *)kCGImageSourceShouldCacheImmediately: @YES,
    };
    CGImageRef thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    return thumbnail;
}

NSImage *dnSquareCover(NSString *artwork) {
    CGImageRef decoded = dnCoverImage(artwork);
    if (!decoded) return nil;
    CGFloat width = CGImageGetWidth(decoded), height = CGImageGetHeight(decoded), side = MIN(width, height);
    CGImageRef square = CGImageCreateWithImageInRect(decoded, CGRectMake((width - side) / 2, (height - side) / 2, side, side));
    CGImageRelease(decoded);
    if (!square) return nil;
    NSImage *image = [[NSImage alloc] initWithCGImage:square size:NSZeroSize];
    CGImageRelease(square);
    return image;
}

@implementation DeskodyNotchPanel
- (BOOL)canBecomeKeyWindow { return self.acceptsKeyboard; }
- (BOOL)canBecomeMainWindow { return NO; }
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    NSEventModifierFlags flags = event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagShift
        | NSEventModifierFlagOption | NSEventModifierFlagControl);
    if (!self.acceptsKeyboard || !(flags & NSEventModifierFlagCommand)) return [super performKeyEquivalent:event];
    NSString *key = event.charactersIgnoringModifiers.lowercaseString;
    if (flags == NSEventModifierFlagCommand) {
        NSString *action = @{@"x":@"cut:", @"c":@"copy:", @"v":@"paste:", @"a":@"selectAll:", @"z":@"undo:"}[key];
        if (action) return [NSApp sendAction:NSSelectorFromString(action) to:nil from:self];
    }
    // The app in front still looks active. Its Quit or Close must not reach Deskody's menu.
    if ([@[@"q", @"w", @"h", @"m", @"n", @","] containsObject:key]) return YES;
    return [super performKeyEquivalent:event];
}
// This overlay intentionally meets the physical top edge, including the menu-bar area.
- (NSRect)constrainFrameRect:(NSRect)frameRect toScreen:(NSScreen *)screen { return frameRect; }
@end
