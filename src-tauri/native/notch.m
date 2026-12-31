#import <Cocoa/Cocoa.h>
#import <ImageIO/ImageIO.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import "notch.h"
#import "notch_audio.h"
#import "notch_search.h"
#import "notch_rules.h"
#import "notch_drawer.h"
#import "notch_suggestions.h"

// An app-owned Space keeps the overlay out of the desktop swipe's sliding
// surfaces. Resolve the WindowServer SPI at runtime so AppKit remains the fallback.
static struct {
    int (*connection)(void);
    uint64_t (*create)(int, int, CFDictionaryRef);
    void (*setLevel)(int, uint64_t, int);
    void (*show)(int, CFArrayRef);
    void (*hide)(int, CFArrayRef);
    void (*destroy)(int, uint64_t);
    void (*addWindows)(int, CFArrayRef, CFArrayRef);
    void (*removeWindows)(int, CFArrayRef, CFArrayRef);
    CFArrayRef (*copyMembership)(int, int, CFArrayRef);
} dnOverlayAPI;

static void dnDestroyOverlaySpace(uint64_t space) {
    if (!space) return;
    int connection = dnOverlayAPI.connection();
    dnOverlayAPI.hide(connection, (__bridge CFArrayRef)@[@(space)]);
    dnOverlayAPI.destroy(connection, space);
}

static uint64_t dnPinWindow(NSWindow *window) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dnOverlayAPI.connection = dlsym(RTLD_DEFAULT, "SLSMainConnectionID");
        dnOverlayAPI.create = dlsym(RTLD_DEFAULT, "CGSSpaceCreate");
        dnOverlayAPI.setLevel = dlsym(RTLD_DEFAULT, "CGSSpaceSetAbsoluteLevel");
        dnOverlayAPI.show = dlsym(RTLD_DEFAULT, "CGSShowSpaces");
        dnOverlayAPI.hide = dlsym(RTLD_DEFAULT, "CGSHideSpaces");
        dnOverlayAPI.destroy = dlsym(RTLD_DEFAULT, "CGSSpaceDestroy");
        dnOverlayAPI.addWindows = dlsym(RTLD_DEFAULT, "CGSAddWindowsToSpaces");
        dnOverlayAPI.removeWindows = dlsym(RTLD_DEFAULT, "CGSRemoveWindowsFromSpaces");
        dnOverlayAPI.copyMembership = dlsym(RTLD_DEFAULT, "CGSCopySpacesForWindows");
    });
    if (!dnOverlayAPI.connection || !dnOverlayAPI.create || !dnOverlayAPI.setLevel || !dnOverlayAPI.show
        || !dnOverlayAPI.hide || !dnOverlayAPI.destroy || !dnOverlayAPI.addWindows || !dnOverlayAPI.removeWindows
        || !dnOverlayAPI.copyMembership || window.windowNumber <= 0) return 0;
    int connection = dnOverlayAPI.connection();
    // One makes this an app-owned overlay rather than a desktop Space.
    uint64_t space = dnOverlayAPI.create(connection, 1, NULL);
    if (!space) return 0;
    NSArray *spaces = @[@(space)], *windows = @[@(window.windowNumber)];
    dnOverlayAPI.setLevel(connection, space, 0);
    dnOverlayAPI.show(connection, (__bridge CFArrayRef)spaces);
    dnOverlayAPI.addWindows(connection, (__bridge CFArrayRef)windows, (__bridge CFArrayRef)spaces);
    // Include system and user Space memberships when checking the request.
    NSArray *membership = CFBridgingRelease(dnOverlayAPI.copyMembership(connection, 0xf, (__bridge CFArrayRef)windows));
    if ([membership containsObject:@(space)]) {
        // The panel can already belong to every desktop Space: when first ordered in
        // before the app becomes an accessory, or after its previous overlay was
        // destroyed. Those memberships would make it slide with desktop swipes.
        NSMutableArray *others = [membership mutableCopy];
        [others removeObject:@(space)];
        if (others.count) dnOverlayAPI.removeWindows(connection, (__bridge CFArrayRef)windows, (__bridge CFArrayRef)others);
        return space;
    }
    dnDestroyOverlaySpace(space);
    return 0;
}

// Room below the camera for the player, an error row, the drawer and the shadow.
static const CGFloat dnCanvasHeight = 440;
static NSString *dnText(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
static NSString *dnL(NSDictionary *snapshot, NSString *key) {
    if ([snapshot[@"settings"][@"language"] isEqual:@"tr"]) return key;
    NSString *value = dnText(snapshot[@"translations"][key]);
    return value.length ? value : key;
}
static NSImage *dnSymbol(NSString *name) { return [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil]; }
static CGFloat dnBarHeight(CGFloat level) { return 1.5 + 15 * level; }
static NSColor *dnDefaultBarColor(void) { return [NSColor colorWithSRGBRed:.9 green:.9 blue:.9 alpha:1]; }
static const NSTimeInterval dnArtworkFade = .26;
static const NSTimeInterval dnArtworkGrace = 5;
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

static NSColor *dnCoverTint(CGImageRef thumbnail) {
    enum { SampleSize = 24, HueCount = 12 };
    uint8_t pixels[SampleSize * SampleSize * 4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(pixels, SampleSize, SampleSize, 8, SampleSize * 4,
        space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!context) return nil;
    CGContextDrawImage(context, CGRectMake(0, 0, SampleSize, SampleSize), thumbnail);
    CGContextRelease(context);

    // Vote by hue so contrasting cover colors don't mix into gray.
    struct { CGFloat weight, r, g, b; } hues[HueCount] = {0};
    NSUInteger opaque = 0;
    for (NSUInteger i = 0; i < sizeof(pixels); i += 4) {
        CGFloat alpha = pixels[i+3];
        if (alpha < 204) continue;
        opaque++;
        CGFloat r = pixels[i] / alpha, g = pixels[i+1] / alpha, b = pixels[i+2] / alpha;
        CGFloat hi = MAX(r, MAX(g, b)), lo = MIN(r, MIN(g, b)), chroma = hi - lo;
        if (chroma < .08 || hi < .12) continue;
        CGFloat hue = hi == r ? (g-b)/chroma : hi == g ? 2+(b-r)/chroma : 4+(r-g)/chroma;
        if (hue < 0) hue += 6;
        NSUInteger bin = (NSUInteger)(hue * HueCount / 6) % HueCount;
        CGFloat weight = chroma * (.55 + .45 * chroma / hi);
        hues[bin].weight += weight;
        hues[bin].r += r * weight;
        hues[bin].g += g * weight;
        hues[bin].b += b * weight;
    }
    NSUInteger best = 0;
    for (NSUInteger i = 1; i < HueCount; ++i)
        if (hues[i].weight > hues[best].weight) best = i;
    if (hues[best].weight <= MAX(1, opaque * .015)) return nil;
    CGFloat r = hues[best].r / hues[best].weight, g = hues[best].g / hues[best].weight;
    CGFloat b = hues[best].b / hues[best].weight;
    CGFloat scale = .56 * .92 / MAX(r, MAX(g, b));
    // Keep even dark cover colors legible on the black notch.
    return [NSColor colorWithSRGBRed:.44+r*scale green:.44+g*scale blue:.44+b*scale alpha:1];
}
static NSString *dnTime(double value) {
    if (!isfinite(value) || value < 0) return @"—:—";
    NSInteger s = (NSInteger)value;
    return s >= 3600 ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)(s/3600), (long)((s/60)%60), (long)(s%60)]
        : [NSString stringWithFormat:@"%ld:%02ld", (long)(s/60), (long)(s%60)];
}
// Public screen APIs, in AppKit points; never hardcode Retina pixel dimensions.
static NSSize dnNotchSize(NSScreen *screen) {
    CGFloat height = screen.safeAreaInsets.top;
    if (height <= 0) return NSMakeSize(180, 28);
    CGFloat width = screen.frame.size.width - screen.auxiliaryTopLeftArea.size.width - screen.auxiliaryTopRightArea.size.width;
    if (width < 80 || width > 400) width = 180;
    return NSMakeSize(width, MAX(24, height));
}
static BOOL dnScreenContainsPointer(NSRect frame, NSPoint point) {
    // Include the top edge, but never points above this display.
    return point.x >= NSMinX(frame) && point.x < NSMaxX(frame)
        && point.y >= NSMinY(frame) && point.y <= NSMaxY(frame);
}
// Identical path topology in both states permits smooth, interruptible interpolation.
static CGPathRef dnPath(CGRect r) CF_RETURNS_RETAINED;
static CGPathRef dnPath(CGRect r) {
    CGFloat x = r.origin.x, y = r.origin.y, w = r.size.width, h = r.size.height;
    CGFloat radius = MIN(24, h * .45), ear = MIN(9, h * .25);
    CGMutablePathRef p = CGPathCreateMutable();
    CGPathMoveToPoint(p, NULL, x-ear, y);
    CGPathAddCurveToPoint(p, NULL, x, y, x, y+ear/2, x, y+ear);
    CGPathAddLineToPoint(p, NULL, x, y+h-radius);
    CGPathAddCurveToPoint(p, NULL, x, y+h-radius*.4, x+radius*.4, y+h, x+radius, y+h);
    CGPathAddLineToPoint(p, NULL, x+w-radius, y+h);
    CGPathAddCurveToPoint(p, NULL, x+w-radius*.4, y+h, x+w, y+h-radius*.4, x+w, y+h-radius);
    CGPathAddLineToPoint(p, NULL, x+w, y+ear);
    CGPathAddCurveToPoint(p, NULL, x+w, y+ear/2, x+w, y, x+w+ear, y);
    CGPathCloseSubpath(p);
    return p;
}

@interface DeskodyNotchPanel : NSPanel
// Only while the user types a search. The panel never activates the application.
@property BOOL acceptsKeyboard;
@end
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
@interface DeskodyNotchView : NSView
@end
@implementation DeskodyNotchView
- (BOOL)isFlipped { return YES; }
- (BOOL)allowsVibrancy { return YES; }
@end
// Decorative wings never intercept controls while fading through an expansion.
@interface DeskodyNotchDecoration : DeskodyNotchView
@end
@implementation DeskodyNotchDecoration
- (NSView *)hitTest:(NSPoint)point { return nil; }
@end
@interface DeskodyNotchCover : DeskodyNotchDecoration
@property(readonly, strong) CALayer *artwork;
- (instancetype)initWithFrame:(NSRect)frame cornerRadius:(CGFloat)radius;
- (void)showImage:(CGImageRef)image animated:(BOOL)animate timing:(CAMediaTimingFunction *)timing;
- (void)finishArtworkAnimation;
@end
@implementation DeskodyNotchCover
- (instancetype)initWithFrame:(NSRect)frame cornerRadius:(CGFloat)radius {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.wantsLayer = YES;
    self.layer.cornerRadius = radius;
    self.layer.masksToBounds = YES;

    NSImageView *placeholder = [[NSImageView alloc] initWithFrame:self.bounds];
    placeholder.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    placeholder.image = dnSymbol(@"music.note");
    placeholder.imageScaling = NSImageScaleProportionallyUpOrDown;
    placeholder.contentTintColor = [NSColor colorWithWhite:1 alpha:.45];
    [placeholder setAccessibilityElement:NO];
    [self addSubview:placeholder];

    NSView *overlay = [[DeskodyNotchDecoration alloc] initWithFrame:self.bounds];
    overlay.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    overlay.wantsLayer = YES;
    [self addSubview:overlay positioned:NSWindowAbove relativeTo:placeholder];
    _artwork = [CALayer layer];
    _artwork.frame = overlay.bounds;
    _artwork.autoresizingMask = kCALayerWidthSizable | kCALayerHeightSizable;
    _artwork.opacity = 0;
    [overlay.layer addSublayer:_artwork];
    return self;
}
- (void)finishArtworkAnimation {
    [self.artwork removeAnimationForKey:@"artworkOpacity"];
    CALayer *current = self.artwork.sublayers.lastObject;
    [current removeAnimationForKey:@"artworkImage"];
    self.artwork.sublayers = current && self.artwork.opacity > 0 ? @[current] : nil;
}
- (void)showImage:(CGImageRef)image animated:(BOOL)animate timing:(CAMediaTimingFunction *)timing {
    CALayer *artwork = self.artwork;
    float fromOpacity = (artwork.presentationLayer ?: artwork).opacity;
    float toOpacity = image ? 1 : 0;
    if (!animate) [self finishArtworkAnimation];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (image) {
        CALayer *incoming = [CALayer layer];
        incoming.frame = artwork.bounds;
        incoming.autoresizingMask = kCALayerWidthSizable | kCALayerHeightSizable;
        incoming.backgroundColor = NSColor.blackColor.CGColor;
        incoming.contentsGravity = kCAGravityResizeAspect;
        incoming.contents = (__bridge id)image;
        if (animate && artwork.sublayers.count && (artwork.opacity > 0 || fromOpacity > 0)) {
            CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
            fade.fromValue = @0;
            fade.toValue = @1;
            fade.duration = dnArtworkFade;
            fade.timingFunction = timing;
            [artwork addSublayer:incoming];
            // Older covers stay underneath until the incoming one is opaque.
            // A second change can start over this blend without a brightness jump.
            [CATransaction setCompletionBlock:^{
                if (incoming.superlayer != artwork) return;
                for (CALayer *older in [artwork.sublayers copy]) {
                    if (older == incoming) break;
                    [older removeFromSuperlayer];
                }
            }];
            [incoming addAnimation:fade forKey:@"artworkImage"];
        } else artwork.sublayers = @[incoming];
    } else if (!animate) artwork.sublayers = nil;
    if (!image && animate) [CATransaction setCompletionBlock:^{
        if (artwork.opacity == 0) artwork.sublayers = nil;
    }];
    artwork.opacity = toOpacity;
    if (animate && fromOpacity != toOpacity) {
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue = @(fromOpacity);
        fade.toValue = @(toOpacity);
        fade.duration = dnArtworkFade;
        fade.timingFunction = timing;
        [artwork addAnimation:fade forKey:@"artworkOpacity"];
    }
    [CATransaction commit];
}
@end
@interface DeskodyNotchButton : NSButton
@property(strong) NSTrackingArea *hoverArea;
@end
@implementation DeskodyNotchButton
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)needsPanelToBecomeKey { return NO; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.hoverArea) [self removeTrackingArea:self.hoverArea];
    self.hoverArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect owner:self userInfo:nil];
    [self addTrackingArea:self.hoverArea];
}
- (void)mouseEntered:(NSEvent *)event { if (self.enabled) self.layer.backgroundColor = [NSColor colorWithWhite:1 alpha:.1].CGColor; }
- (void)mouseExited:(NSEvent *)event { self.layer.backgroundColor = NSColor.clearColor.CGColor; }
@end
@class DeskodyNotchHost;
@interface DeskodyNotchSlider : NSSlider
@property(weak) DeskodyNotchHost *host;
@property(copy) NSString *playerID;
@property(copy) NSString *trackID;
@property BOOL dragging;
@property double dragDuration;
@property double dragDisplayDuration;
@end
@interface DeskodyNotchHost : NSObject
@property DeskodyMenuAction callback;
@property(strong) NSDictionary *snapshot;
@property(strong) DeskodyNotchPanel *panel;
@property uint64_t overlaySpace;
@property(strong) NSScreen *screen;
@property(strong) DeskodyNotchView *root;
@property(strong) NSView *body;
@property(strong) NSView *compact;
@property(strong) CAShapeLayer *shape;
@property(strong) CAShapeLayer *clip;
@property(strong) CAGradientLayer *glow;
@property(strong) NSTextField *titleLabel;
@property(strong) NSTextField *artistLabel;
@property(strong) NSTextField *sourceLabel;
@property(strong) NSTextField *elapsed;
@property(strong) NSTextField *duration;
@property(strong) NSTextField *errorLabel;
@property(strong) DeskodyNotchCover *cover;
@property(strong) DeskodyNotchCover *miniCover;
@property(strong) NSButton *previous;
@property(strong) NSButton *play;
@property(strong) NSButton *next;
// Opens and closes the page with flow control and the rules.
@property(strong) NSButton *flow;
// The rule in effect. Only while flow control is on, in a row of its own.
@property(strong) NSTextField *contextLabel;
@property(strong) NSImageView *contextIcon;
@property(strong) NSButton *browse;
@property(strong) NSButton *collapse;
@property(strong) NSButton *search;
@property(strong) DeskodyNotchSearch *searchView;
@property(strong) DeskodyNotchRules *rulesView;
@property BOOL showingRules;
// Below the player: what comes next, or the lyrics. Each button opens and closes its own.
@property(strong) DeskodyNotchDrawer *drawer;
@property(strong) DeskodyNotchSuggestions *suggestions;
// Above the last cover.
@property(strong) NSButton *refresh;
@property(strong) NSProgressIndicator *refreshSpinner;
// A suggested song is on its way to the queue.
@property BOOL queueing;
@property(strong) NSButton *upcoming;
@property(strong) NSButton *lyrics;
// Switches the service has not confirmed yet ({rule ID: on}; flow control has an empty ID),
// and the one on its way.
@property(strong) NSMutableDictionary<NSString *, NSNumber *> *toggles;
@property(copy) NSString *toggling;
@property BOOL toggled;
@property(weak) NSWindow *previousKeyWindow;
@property BOOL searching;
@property BOOL choosing;
@property(strong) NSButton *resume;
@property(strong) NSButton *like;
@property(strong) NSButton *keep;
@property(strong) NSButton *repeat;
@property(strong) NSButton *shuffle;
@property(strong) NSButton *undo;
@property(strong) NSButton *back;
@property(strong) NSButton *forward;
@property(strong) NSButton *save;
// The song being saved; it stays the same when the next one starts.
@property(copy) NSDictionary *saving;
@property(copy) NSString *savedNotice;
@property BOOL undoable;
// A seek was asked for while another command was on its way. It follows that command.
@property BOOL seekAgain;
@property(copy) NSString *notice;
@property(strong) NSTimer *noticeTimer;
// The command in flight came from the search view.
@property BOOL searchCommand;
@property(strong) DeskodyNotchSlider *seek;
@property(strong) NSArray<CALayer *> *bars;
@property(strong) id globalMonitor;
@property(strong) id localMonitor;
@property(strong) NSTimer *compactTimer;
@property(strong) NSTimer *audioTimer;
@property(strong) DeskodyNotchAudio *audio;
@property(strong) NSTimer *progressTimer;
@property(strong) NSTimer *hoverTimer;
@property(strong) NSTimer *spaceTimer;
@property(strong) NSTimer *visibilityTimer;
@property(strong) NSTimer *closeTimer;
@property(strong) NSTimer *artworkTimer;
@property(copy) NSString *artworkSource;
@property(copy) NSString *displayedArtwork;
@property(copy) NSString *localError;
@property(strong) NSDictionary *pendingSeek;
@property BOOL expanded;
@property BOOL busy;
// The running command changes a song in up next.
@property BOOL editing;
@property BOOL suspended;
@property BOOL enabled;
@property BOOL showNowPlaying;
@property BOOL showFullscreen;
@property BOOL hoverSuppressed;
@property BOOL reducedMotion;
@property BOOL visualizing;
@property NSPoint lastPointer;
@property NSSize notchSize;
@property NSRect closedRect;
@property NSRect openedRect;
@property NSTimeInterval lastObserve;
- (void)applySnapshot:(NSDictionary *)snapshot;
- (void)updatePointer:(NSPoint)point;
- (void)setExpanded:(BOOL)expanded animated:(BOOL)animated;
- (NSDictionary *)player;
- (void)syncMedia;
- (void)releaseSearch;
- (void)seekChanged:(DeskodyNotchSlider *)slider;
- (void)stop;
@end
@implementation DeskodyNotchSlider
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)needsPanelToBecomeKey { return NO; }
- (void)mouseDown:(NSEvent *)event {
    self.dragDuration = self.maxValue + .05;
    self.dragDisplayDuration = [[self.host player][@"displayDuration"] doubleValue];
    self.dragging = YES;
    [super mouseDown:event];
    self.dragging = NO;
    [self.host seekChanged:self]; // One transport request on release; changes above only preview.
    self.dragDisplayDuration = 0;
    [self.host updatePointer:NSEvent.mouseLocation];
}
@end
static NSTextField *dnLabel(NSView *parent, NSRect frame, CGFloat size, BOOL bold) {
    NSTextField *view = [NSTextField labelWithString:@""];
    view.frame = frame;
    view.font = [NSFont systemFontOfSize:size weight:bold ? NSFontWeightSemibold : NSFontWeightRegular];
    view.textColor = bold ? NSColor.whiteColor : [NSColor colorWithWhite:1 alpha:.5];
    view.lineBreakMode = NSLineBreakByTruncatingTail;
    [parent addSubview:view];
    return view;
}
static NSButton *dnButton(NSView *parent, NSRect frame, NSString *symbol, id target, SEL action) {
    DeskodyNotchButton *button = [DeskodyNotchButton buttonWithImage:dnSymbol(symbol) target:target action:action];
    button.frame = frame; button.bordered = NO;
    button.imageScaling = NSImageScaleProportionallyDown;
    button.contentTintColor = NSColor.whiteColor;
    button.wantsLayer = YES; button.layer.cornerRadius = 10;
    [parent addSubview:button];
    return button;
}
static NSString *dnJSON(NSDictionary *value) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:value options:0 error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"";
}
@implementation DeskodyNotchHost
- (instancetype)init {
    if (!(self = [super init])) return nil;
    [self createPanelWithFrame:NSMakeRect(0, 0, 464, dnCanvasHeight)];
    self.root = [[DeskodyNotchView alloc] initWithFrame:NSMakeRect(0, 0, 464, dnCanvasHeight)];
    self.root.wantsLayer = YES;
    [self.root setAccessibilityLabel:@"Deskody Notch"];
    self.panel.contentView = self.root;
    self.shape = [CAShapeLayer layer]; self.shape.fillColor = NSColor.blackColor.CGColor;
    self.shape.strokeColor = [NSColor colorWithWhite:1 alpha:.09].CGColor; self.shape.lineWidth = .5;
    self.shape.shadowColor = NSColor.blackColor.CGColor; self.shape.shadowOpacity = .4;
    self.shape.shadowRadius = 12; self.shape.shadowOffset = CGSizeMake(0, 6);
    [self.root.layer addSublayer:self.shape];
    NSView *clipped = [[DeskodyNotchView alloc] initWithFrame:self.root.bounds];
    clipped.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    clipped.wantsLayer = YES; self.clip = [CAShapeLayer layer]; clipped.layer.mask = self.clip;
    [self.root addSubview:clipped];
    self.glow = [CAGradientLayer layer];
    self.glow.colors = @[(id)[NSColor colorWithRed:.07 green:.055 blue:.09 alpha:1].CGColor, (id)NSColor.blackColor.CGColor];
    self.glow.startPoint = CGPointMake(0, 1); self.glow.endPoint = CGPointMake(1, 0);
    [clipped.layer addSublayer:self.glow];
    self.body = [[DeskodyNotchView alloc] initWithFrame:NSMakeRect(12, 0, 440, dnCanvasHeight-20)];
    self.body.wantsLayer = YES; [clipped addSubview:self.body];
    self.compact = [[DeskodyNotchDecoration alloc] initWithFrame:clipped.bounds];
    self.compact.wantsLayer = YES; [clipped addSubview:self.compact];
    self.cover = [[DeskodyNotchCover alloc] initWithFrame:NSMakeRect(24, 8, 56, 56) cornerRadius:12];
    [self.cover setAccessibilityElement:YES];
    [self.cover setAccessibilityRole:NSAccessibilityImageRole];
    [self.body addSubview:self.cover];
    self.miniCover = [[DeskodyNotchCover alloc] initWithFrame:NSZeroRect cornerRadius:5];
    [self.compact addSubview:self.miniCover];
    self.displayedArtwork = @"";
    NSMutableArray *bars = [NSMutableArray new];
    for (NSUInteger i=0; i<DNBandCount; i++) {
        CALayer *bar = [CALayer layer]; bar.backgroundColor = dnDefaultBarColor().CGColor;
        [self.compact.layer addSublayer:bar]; [bars addObject:bar];
    }
    self.bars = bars;
    self.sourceLabel = dnLabel(self.body, NSMakeRect(96, 8, 315, 13), 10, NO);
    self.titleLabel = dnLabel(self.body, NSMakeRect(96, 24, 315, 21), 16, YES);
    self.artistLabel = dnLabel(self.body, NSMakeRect(96, 47, 315, 17), 12, NO);
    self.seek = [[DeskodyNotchSlider alloc] initWithFrame:NSMakeRect(23, 69, 394, 16)];
    self.seek.host = self; self.seek.continuous = YES;
    self.seek.controlSize = NSControlSizeSmall;
    self.seek.target = self; self.seek.action = @selector(seekChanged:);
    self.seek.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    [self.body addSubview:self.seek];
    self.elapsed = dnLabel(self.body, NSMakeRect(25, 87, 80, 13), 10, NO);
    self.duration = dnLabel(self.body, NSMakeRect(335, 87, 80, 13), 10, NO);
    self.duration.alignment = NSTextAlignmentRight;
    self.elapsed.font = self.duration.font = [NSFont monospacedDigitSystemFontOfSize:10 weight:NSFontWeightRegular];
    self.previous = dnButton(self.body, NSMakeRect(114, 104, 32, 30), @"backward.end.fill", self, @selector(previousPressed:));
    self.play = dnButton(self.body, NSMakeRect(202, 100, 36, 36), @"play.fill", self, @selector(playPressed:));
    self.next = dnButton(self.body, NSMakeRect(294, 104, 32, 30), @"forward.end.fill", self, @selector(nextPressed:));
    self.back = dnButton(self.body, NSMakeRect(154, 104, 32, 30), @"gobackward.10", self, @selector(backPressed:));
    self.forward = dnButton(self.body, NSMakeRect(254, 104, 32, 30), @"goforward.10", self, @selector(forwardPressed:));
    self.play.image = [dnSymbol(@"play.fill") imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:24 weight:NSFontWeightSemibold]];
    self.contextIcon = [[NSImageView alloc] initWithFrame:NSMakeRect(26, 146, 12, 12)];
    self.contextIcon.image = dnSymbol(@"waveform.circle.fill");
    self.contextIcon.imageScaling = NSImageScaleProportionallyUpOrDown;
    self.contextIcon.contentTintColor = [NSColor colorWithWhite:1 alpha:.5];
    [self.contextIcon setAccessibilityElement:NO];
    [self.body addSubview:self.contextIcon];
    self.contextLabel = dnLabel(self.body, NSMakeRect(41, 145, 300, 14), 10, NO);
    self.resume = dnButton(self.body, NSMakeRect(164, 140, 24, 24), @"arrow.counterclockwise", self, @selector(resumePressed:));
    self.like = dnButton(self.body, NSMakeRect(34, 104, 30, 30), @"heart", self, @selector(likePressed:));
    self.save = dnButton(self.body, NSMakeRect(72, 104, 30, 30), @"plus.circle", self, @selector(savePressed:));
    self.repeat = dnButton(self.body, NSMakeRect(338, 104, 30, 30), @"repeat", self, @selector(repeatPressed:));
    self.shuffle = dnButton(self.body, NSMakeRect(376, 104, 30, 30), @"shuffle", self, @selector(shufflePressed:));
    self.keep = dnButton(self.body, NSMakeRect(136, 140, 24, 24), @"pin", self, @selector(keepPressed:));
    self.errorLabel = dnLabel(self.body, NSMakeRect(24, 174, 394, 28), 10, NO);
    self.errorLabel.textColor = [NSColor colorWithRed:1 green:.66 blue:.55 alpha:1];
    self.errorLabel.maximumNumberOfLines = 2;
    self.undo = dnButton(self.body, NSMakeRect(346, 172, 72, 20), @"arrow.uturn.backward", self, @selector(undoPressed:));
    self.undo.imagePosition = NSNoImage; self.undo.font = [NSFont systemFontOfSize:10 weight:NSFontWeightSemibold];
    self.undo.hidden = YES;
    self.upcoming = [self drawerButton];
    self.lyrics = [self drawerButton];
    [self createDrawer];
    [self createSuggestions];
    self.flow = dnButton(clipped, NSMakeRect(28, 4, 30, 24), @"waveform.circle", self, @selector(flowPressed:));
    self.browse = dnButton(clipped, NSMakeRect(60, 4, 30, 24), @"books.vertical", self, @selector(browsePressed:));
    self.collapse = dnButton(clipped, NSMakeRect(406, 4, 30, 24), @"chevron.up", self, @selector(collapsePressed:));
    self.search = dnButton(clipped, NSMakeRect(374, 4, 30, 24), @"magnifyingglass", self, @selector(searchPressed:));
    [self createSearchIn:clipped];
    [self createRulesIn:clipped];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(windowResignedKey:) name:NSWindowDidResignKeyNotification object:nil];
    [center addObserver:self selector:@selector(screenChanged:) name:NSApplicationDidChangeScreenParametersNotification object:nil];
    NSNotificationCenter *workspace = NSWorkspace.sharedWorkspace.notificationCenter;
    for (NSNotificationName name in @[NSWorkspaceWillSleepNotification, NSWorkspaceScreensDidSleepNotification, NSWorkspaceSessionDidResignActiveNotification])
        [workspace addObserver:self selector:@selector(suspend:) name:name object:nil];
    for (NSNotificationName name in @[NSWorkspaceDidWakeNotification, NSWorkspaceScreensDidWakeNotification, NSWorkspaceSessionDidBecomeActiveNotification])
        [workspace addObserver:self selector:@selector(wake:) name:name object:nil];
    [workspace addObserver:self selector:@selector(spaceChanged:) name:NSWorkspaceActiveSpaceDidChangeNotification object:nil];
    [workspace addObserver:self selector:@selector(accessibilityChanged:) name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    return self;
}
- (void)createSearchIn:(NSView *)parent {
    self.searchView = [[DeskodyNotchSearch alloc] initWithFrame:self.body.frame];
    self.searchView.hidden = YES;
    self.searchView.layer.opacity = 0;
    [parent addSubview:self.searchView positioned:NSWindowBelow relativeTo:self.flow];
    __weak DeskodyNotchHost *weakSelf = self;
    self.searchView.translate = ^NSString *(NSString *key) { return dnL(weakSelf.snapshot, key); };
    self.searchView.onSearch = ^(NSUInteger request, NSString *kind, NSString *query) {
        NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"request":@(request), @"kind":kind, @"query":query} options:0 error:nil];
        if (data) weakSelf.callback("search", [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding].UTF8String, false);
    };
    self.searchView.onPlay = ^(NSDictionary *item) {
        DeskodyNotchHost *host = weakSelf;
        if (host.busy) return;
        host.choosing = YES;
        [host send:@"playTarget" payload:dnJSON(item) enabled:NO];
    };
    self.searchView.onQueue = ^BOOL (NSDictionary *item) { return [weakSelf sendFromSearch:@"queue" payload:item[@"url"] enabled:NO]; };
    self.searchView.onFavorite = ^(NSDictionary *item, BOOL favorite) {
        [weakSelf sendFromSearch:@"favorite" payload:dnJSON(item) enabled:favorite];
    };
    self.searchView.onPlaylists = ^(NSUInteger request) {
        DeskodyNotchHost *host = weakSelf;
        NSMutableDictionary *payload = [host.saving mutableCopy];
        payload[@"request"] = @(request);
        if (payload) host.callback("playlists", dnJSON(payload).UTF8String, false);
    };
    self.searchView.onCollection = ^(NSUInteger request) {
        weakSelf.callback("collection", dnJSON(@{@"request":@(request)}).UTF8String, false);
    };
    self.searchView.onSave = ^(NSDictionary *playlist) {
        DeskodyNotchHost *host = weakSelf;
        if (host.busy || !host.saving) return;
        NSMutableDictionary *payload = [host.saving mutableCopy];
        payload[@"playlist"] = playlist[@"id"];
        host.choosing = YES;
        host.savedNotice = [dnL(host.snapshot, @"“{}” listesine kaydedildi") stringByReplacingOccurrencesOfString:@"{}" withString:playlist[@"title"]];
        [host send:@"savePlaylist" payload:dnJSON(payload) enabled:NO];
    };
    self.searchView.onClearRecents = ^{ [weakSelf sendFromSearch:@"clearRecents" payload:nil enabled:NO]; };
    self.searchView.onClose = ^{ [weakSelf endSearch]; };
    self.searchView.onResize = ^{ [weakSelf updateOpenedHeightAnimated:YES]; };
}
- (NSButton *)drawerButton {
    NSButton *button = dnButton(self.body, NSMakeRect(0, 0, 60, 22), @"text.quote", self, @selector(drawerPressed:));
    button.imagePosition = NSNoImage;
    button.layer.cornerRadius = 7;
    return button;
}
- (void)createDrawer {
    self.drawer = [[DeskodyNotchDrawer alloc] initWithFrame:NSZeroRect];
    [self.body addSubview:self.drawer];
    __weak DeskodyNotchHost *weakSelf = self;
    self.drawer.translate = ^NSString *(NSString *key) { return dnL(weakSelf.snapshot, key); };
    self.drawer.onRequest = ^(NSUInteger request, NSString *kind) {
        NSDictionary *player = [weakSelf player];
        weakSelf.callback(kind.UTF8String, dnJSON(@{@"request":@(request), @"playerId":dnText(player[@"id"]),
            @"trackId":dnText(player[@"trackId"])}).UTF8String, false);
    };
    self.drawer.onResize = ^{ [weakSelf updateOpenedHeightAnimated:YES]; };
    self.drawer.onEdit = ^BOOL (NSString *entry, NSDictionary *edit) {
        DeskodyNotchHost *host = weakSelf;
        if (!host || host.busy) return NO;
        host.editing = YES;
        [host send:@"queueEdit" payload:dnJSON(@{@"playerId":dnText([host player][@"id"]), @"entry":entry, @"edit":edit}) enabled:NO];
        return YES;
    };
    self.drawer.onRelease = ^{ [weakSelf updatePointer:NSEvent.mouseLocation]; };
}
- (void)createSuggestions {
    self.suggestions = [[DeskodyNotchSuggestions alloc] initWithFrame:NSMakeRect(0, 18, 0, 36)];
    [self.body addSubview:self.suggestions];
    __weak DeskodyNotchHost *weakSelf = self;
    self.suggestions.translate = ^NSString *(NSString *key) { return dnL(weakSelf.snapshot, key); };
    self.suggestions.onRequest = ^(NSUInteger request, BOOL more) {
        weakSelf.callback("suggestions", dnJSON(@{@"request":@(request), @"playerId":dnText([weakSelf player][@"id"]), @"more":@(more)}).UTF8String, false);
    };
    self.suggestions.onError = ^(NSString *error) { [weakSelf showNotice:error]; };
    self.refresh = dnButton(self.body, NSMakeRect(398, -1, 18, 18), @"arrow.clockwise", self, @selector(refreshPressed:));
    self.refresh.image = [self.refresh.image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:10 weight:NSFontWeightSemibold]];
    self.refresh.imageScaling = NSImageScaleNone;
    self.refresh.contentTintColor = [NSColor colorWithWhite:1 alpha:.5];
    self.refresh.layer.cornerRadius = 6;
    self.refreshSpinner = [[NSProgressIndicator alloc] initWithFrame:NSInsetRect(self.refresh.bounds, 4, 4)];
    self.refreshSpinner.style = NSProgressIndicatorStyleSpinning;
    self.refreshSpinner.controlSize = NSControlSizeMini;
    self.refreshSpinner.displayedWhenStopped = NO;
    self.refreshSpinner.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    [self.refresh addSubview:self.refreshSpinner];
    self.suggestions.onChange = ^{ [weakSelf syncTitle]; };
    self.suggestions.onPlay = ^BOOL (NSDictionary *song) {
        DeskodyNotchHost *host = weakSelf;
        if (!host || host.busy) return NO;
        [host send:@"playTarget" payload:dnJSON(song) enabled:NO];
        return YES;
    };
    self.suggestions.onQueue = ^(NSDictionary *song) {
        DeskodyNotchHost *host = weakSelf;
        if (!host || host.busy) return;
        host.queueing = YES;
        [host send:@"queue" payload:song[@"url"] enabled:NO];
    };
    self.suggestions.onRelease = ^{ [weakSelf updatePointer:NSEvent.mouseLocation]; };
}
- (void)refreshPressed:(id)sender { [self showNotice:nil]; [self.suggestions refresh]; }
// The current song, or the suggestion under the pointer in its place. The covers take the room
// that the current song's name leaves, and never move while another name is shown.
- (void)syncTitle {
    NSDictionary *player = [self player], *pointed = self.suggestions.pointed;
    NSString *title = dnText(player[@"track"]).length ? player[@"track"] : dnL(self.snapshot, @"Müziğin, bir dokunuş uzağında.");
    NSString *artist = dnText(player[@"artist"]).length ? player[@"artist"] : dnL(self.snapshot, @"Spotify veya YouTube Music’i aç");
    NSString *source = [dnL(self.snapshot, dnText(player[@"name"])) uppercaseString];
    self.titleLabel.stringValue = title; self.artistLabel.stringValue = artist; self.sourceLabel.stringValue = source;
    CGFloat text = 0, left = NSMinX(self.titleLabel.frame), right = 416;
    for (NSTextField *label in @[self.titleLabel, self.artistLabel, self.sourceLabel]) text = MAX(text, ceil(label.cell.cellSize.width));
    CGFloat covers = [self.suggestions widthIn:right - left - text - 14];
    [self.suggestions setFrame:NSMakeRect(right - covers, 18, covers, 36)];
    BOOL refreshing = self.suggestions.refreshing;
    self.refresh.hidden = !covers;
    self.refresh.enabled = !refreshing;
    self.refresh.imagePosition = refreshing ? NSNoImage : NSImageOnly;
    self.refresh.toolTip = dnL(self.snapshot, @"Yenile");
    [self.refresh setAccessibilityLabel:self.refresh.toolTip];
    if (refreshing) [self.refreshSpinner startAnimation:nil]; else [self.refreshSpinner stopAnimation:nil];
    for (NSTextField *label in @[self.titleLabel, self.artistLabel, self.sourceLabel]) {
        NSRect frame = label.frame;
        frame.size.width = covers ? right - covers - 14 - left : 315;
        label.frame = frame;
    }
    if (pointed) {
        self.titleLabel.stringValue = pointed[@"title"]; self.artistLabel.stringValue = pointed[@"artist"];
        self.sourceLabel.stringValue = dnL(self.snapshot, @"ÖNERİLEN ŞARKI");
    }
    self.titleLabel.toolTip = self.titleLabel.stringValue; self.artistLabel.toolTip = self.artistLabel.stringValue;
    self.miniCover.toolTip = title;
}
- (void)drawerPressed:(NSButton *)button {
    NSString *kind = button == self.lyrics ? @"lyrics" : @"upcoming";
    if ([self.drawer.kind isEqual:kind]) [self.drawer closeAnimated:!self.reducedMotion];
    else [self.drawer open:kind song:[self drawerSongFor:kind]];
    [self syncMedia];
}
// Read again when this changes. Shuffling changes what comes next, but not the words.
- (NSString *)drawerSongFor:(NSString *)kind {
    NSDictionary *player = [self player];
    NSString *song = [NSString stringWithFormat:@"%@|%@", dnText(player[@"id"]), dnText(player[@"trackId"])];
    return [kind isEqual:@"lyrics"] ? song : [NSString stringWithFormat:@"%@|%@", song, player[@"shuffle"]];
}
- (BOOL)offersDrawer:(NSString *)kind {
    return [self.snapshot[[kind isEqual:@"lyrics"] ? @"hasLyrics" : @"hasUpcoming"] isEqual:@YES];
}
// Up next begins the player's last row and lyrics end it.
- (void)syncDrawer {
    NSString *kind = self.drawer.kind;
    if (kind && ![self offersDrawer:kind]) [self.drawer closeAnimated:NO];
    // Not while another page covers it: coming back reads it again.
    else if (kind && self.expanded && !self.searching && !self.showingRules) [self.drawer open:kind song:[self drawerSongFor:kind]];
    // One width for both, so that they mirror each other.
    CGFloat width = 0;
    for (NSButton *button in @[self.upcoming, self.lyrics]) {
        BOOL words = button == self.lyrics, open = [self.drawer.kind isEqual:words ? @"lyrics" : @"upcoming"];
        button.hidden = ![self offersDrawer:words ? @"lyrics" : @"upcoming"];
        if (button.hidden) continue;
        NSString *title = dnL(self.snapshot, words ? @"Sözler" : @"Sıradakiler");
        NSFont *font = [NSFont systemFontOfSize:11 weight:NSFontWeightMedium];
        button.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{NSFontAttributeName:font,
            NSForegroundColorAttributeName:[NSColor colorWithWhite:1 alpha:open ? 1 : .6]}];
        width = MAX(width, ceil([title sizeWithAttributes:@{NSFontAttributeName:font}].width) + 18);
        button.enabled = [self controlsReady];
        button.layer.borderColor = [NSColor colorWithWhite:1 alpha:open ? .35 : .14].CGColor;
        button.layer.borderWidth = 1;
        button.toolTip = open ? dnL(self.snapshot, words ? @"Sözleri kapat" : @"Sıradakileri kapat") : title;
        [button setAccessibilityLabel:title];
        [button setAccessibilityExpanded:open];
    }
    // In line with the cover and the timeline.
    self.upcoming.frame = NSMakeRect(24, 141, width, 22);
    self.lyrics.frame = NSMakeRect(self.body.bounds.size.width - 24 - width, 141, width, 22);
}
// The rule's name with its buttons: in the middle between up next and lyrics, at the free end
// beside up next alone, and otherwise from one end of the row to the other.
- (void)layoutContext {
    BOOL upcoming = !self.upcoming.hidden, lyrics = !self.lyrics.hidden;
    CGFloat left = upcoming ? NSMaxX(self.upcoming.frame) + 10 : 26;
    CGFloat right = lyrics ? NSMinX(self.lyrics.frame) - 6 : 420;
    CGFloat buttons = 0;
    for (NSButton *button in @[self.resume, self.keep]) if (!button.hidden) buttons += 28;
    // Without a button at its end, the name stops where the timeline does.
    if (!lyrics && !buttons) right = 416;
    CGFloat name = MAX(0, right - left - 15 - buttons);
    if (upcoming || lyrics) name = MIN(name, ceil(self.contextLabel.cell.cellSize.width) + 1);
    CGFloat width = 15 + name + buttons;
    CGFloat x = !upcoming && !lyrics ? left
        : upcoming && lyrics ? MIN(MAX(left, (self.body.bounds.size.width - width) / 2), right - width)
        : upcoming ? right - width : left;
    self.contextIcon.frame = NSMakeRect(x, 146, 12, 12);
    self.contextLabel.frame = NSMakeRect(x + 15, 145, name, 14);
    x += 15 + name;
    for (NSButton *button in @[self.resume, self.keep]) {
        if (button.hidden) continue;
        button.frame = NSMakeRect(x + 4, 140, 24, 24);
        x += 28;
    }
}
- (void)createRulesIn:(NSView *)parent {
    self.toggles = [NSMutableDictionary new];
    self.rulesView = [[DeskodyNotchRules alloc] initWithFrame:self.body.frame];
    self.rulesView.hidden = YES;
    self.rulesView.layer.opacity = 0;
    [parent addSubview:self.rulesView positioned:NSWindowBelow relativeTo:self.flow];
    __weak DeskodyNotchHost *weakSelf = self;
    self.rulesView.translate = ^NSString *(NSString *key) { return dnL(weakSelf.snapshot, key); };
    self.rulesView.onToggle = ^(NSString *rule, BOOL enabled) {
        weakSelf.toggles[rule] = @(enabled);
        [weakSelf sendToggle];
        [weakSelf syncMedia];
    };
    self.rulesView.onOpen = ^{ [weakSelf openPressed:nil]; };
}
// Several switches can be flipped in a row; each follows the command before it.
- (void)sendToggle {
    NSString *rule = self.toggles.allKeys.firstObject;
    if (self.busy || !rule) return;
    self.toggling = rule;
    self.toggled = self.toggles[rule].boolValue;
    [self send:rule.length ? @"rule" : @"enabled" payload:rule enabled:self.toggled];
}
// The page needs no keyboard. Like the player, it closes when the pointer leaves.
- (void)showRules:(BOOL)show {
    if (self.showingRules == show || (show && !self.expanded)) return;
    [self releaseSearch];
    self.localError = nil;
    // Settles the player's own height first, so that turning the page moves straight to it.
    if (show) [self showNotice:nil]; else [self syncMedia];
    self.showingRules = self.rulesView.active = show;
    if (!show) [self.drawer reload];
    [self syncRules];
    if (show) [self.rulesView scrollToTop];
    [self turnPage];
}
- (void)syncRules {
    if (self.showingRules) [self.rulesView showSnapshot:self.snapshot waiting:self.toggles
        error:self.localError ?: dnText(self.snapshot[@"status"][@"error"])];
}
- (NSString *)searchSource { return dnText(self.snapshot[@"searchSource"]); }
// The user's library at the service of the committed player.
- (BOOL)hasCollection { return [self searchSource].length && [self.snapshot[@"hasCollection"] isEqual:@YES]; }
- (void)beginSearch { [self beginSearchForSong:nil browsing:NO]; }
// Opens the search, the choice of a playlist for a song, or the library.
- (void)beginSearchForSong:(NSString *)song browsing:(BOOL)browsing {
    if (!self.expanded || self.searching || ![self searchSource].length) return;
    self.localError = nil;
    if (!song) self.saving = nil;
    self.savedNotice = nil;
    [self showNotice:nil];
    self.showingRules = self.rulesView.active = NO;
    self.searching = self.searchView.active = YES;
    if (browsing) [self.searchView resetForCollectionOf:[self searchSource]];
    else [self.searchView resetForSource:[self searchSource] song:song];
    // A nonactivating panel takes the keyboard without changing the frontmost app or Space.
    self.previousKeyWindow = NSApp.keyWindow;
    self.panel.acceptsKeyboard = YES;
    [self.panel makeKeyWindow];
    [self.panel makeFirstResponder:self.searchView.field];
    [self turnPage];
}
// Back to the player.
- (void)endSearch {
    if (!self.searching) return;
    [self releaseSearch];
    // Music may have been added to the queue.
    [self.drawer reload];
    [self turnPage];
}
- (void)releaseSearch {
    if (!self.searching) return;
    self.searching = self.searchView.active = NO;
    self.saving = nil;
    [self.panel makeFirstResponder:nil];
    self.panel.acceptsKeyboard = NO;
    if (!self.panel.keyWindow) return;
    NSWindow *previous = self.previousKeyWindow;
    // Hand the keyboard back without ordering the panel out, which would drop its Space.
    if (previous.visible && previous != self.panel) [previous makeKeyWindow];
    else [self.panel resignKeyWindow];
}
- (void)windowResignedKey:(NSNotification *)notification {
    // Another window took the keyboard; the search can no longer receive text.
    if (self.searching && notification.object == self.panel) [self setExpanded:NO animated:YES];
}
// Shows the player, the search or the rules, whichever is current now.
- (void)turnPage {
    // The height also changes the page; pages of equal height still need to change places.
    if (![self updateOpenedHeightAnimated:YES]) [self setExpanded:self.expanded animated:YES];
}
// Without flow control there is no rule to name and nothing to pin. The last row then only
// stays for the drawer's buttons.
- (CGFloat)playerHeight {
    return [self.snapshot[@"settings"][@"enabled"] isEqual:@YES] || [self offersDrawer:@"upcoming"] || [self offersDrawer:@"lyrics"] ? 172 : 148;
}
- (BOOL)updateOpenedHeightAnimated:(BOOL)animated {
    // The body starts three points below the camera, like the other pages.
    CGFloat drawer = self.drawer.desiredHeight;
    if (self.drawer.kind) self.drawer.frame = NSMakeRect(0, [self playerHeight] - 3 + (self.errorLabel.stringValue.length ? 38 : 0),
        self.body.bounds.size.width, drawer);
    CGFloat height = self.notchSize.height + (self.searching ? 3 + self.searchView.desiredHeight
        : self.showingRules ? 3 + self.rulesView.desiredHeight
        // Reserve an error row only when needed; camera-safe header height never changes.
        : [self playerHeight] + (self.errorLabel.stringValue.length ? 38 : 0) + drawer);
    if (self.openedRect.size.height == height) return NO;
    NSRect rect = self.openedRect; rect.size.height = height; self.openedRect = rect;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    self.glow.frame = rect;
    [CATransaction commit];
    if (!self.expanded) return NO;
    [self setExpanded:YES animated:animated];
    return YES;
}
- (void)createPanelWithFrame:(NSRect)frame {
    self.panel = [[DeskodyNotchPanel alloc] initWithContentRect:frame
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
    self.panel.title = @"Deskody Notch";
    self.panel.releasedWhenClosed = NO;
    self.panel.floatingPanel = YES; self.panel.hidesOnDeactivate = NO;
    self.panel.becomesKeyOnlyIfNeeded = YES;
    self.panel.level = NSMainMenuWindowLevel + 1;
    [self updateCollectionBehavior];
    self.panel.opaque = NO; self.panel.backgroundColor = NSColor.clearColor;
    self.panel.hasShadow = NO; self.panel.movable = NO;
    self.panel.animationBehavior = NSWindowAnimationBehaviorNone;
    self.panel.ignoresMouseEvents = YES;
    self.panel.acceptsMouseMovedEvents = YES;
    self.panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
}
- (void)updateCollectionBehavior {
    NSWindowCollectionBehavior behavior = NSWindowCollectionBehaviorCanJoinAllSpaces
        | NSWindowCollectionBehaviorStationary | NSWindowCollectionBehaviorIgnoresCycle;
    // FullScreenNone keeps this nonactivating panel on desktop Spaces.
    behavior |= self.showFullscreen ? NSWindowCollectionBehaviorFullScreenAuxiliary : NSWindowCollectionBehaviorFullScreenNone;
    // Avoid Clang's availability runtime helper: Rust links the final executable.
    if ([NSProcessInfo.processInfo isOperatingSystemAtLeastVersion:(NSOperatingSystemVersion){13, 0, 0}]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
        behavior |= NSWindowCollectionBehaviorCanJoinAllApplications;
#pragma clang diagnostic pop
    }
    self.panel.collectionBehavior = behavior;
}
- (BOOL)panelIsOnScreen {
    // An overlay Space stays visible even when AppKit reports that its panel
    // is not a member of the current desktop or fullscreen Space.
    return self.panel.visible && (self.overlaySpace || self.panel.onActiveSpace);
}
- (void)reconcileInteraction {
    if (!self.enabled || self.suspended || !self.screen) return;
    if ([self panelIsOnScreen]) {
        [self startInteraction];
        [self syncMedia];
    } else [self stopInteraction];
}
- (void)showPanel {
    if (!self.enabled || self.suspended || !self.screen) return;
    // AppKit handles desktop/fullscreen membership while the panel stays ordered in.
    if (!self.panel.visible) [self.panel orderFrontRegardless];
    if (self.showFullscreen && !self.overlaySpace) self.overlaySpace = dnPinWindow(self.panel);
    [self spaceChanged:nil];
}
- (void)hidePanel {
    [self.panel orderOut:nil];
    [self finishArtworkAnimations];
    if (self.artworkTimer) [self presentArtwork:NULL tint:nil source:@""];
    dnDestroyOverlaySpace(self.overlaySpace);
    self.overlaySpace = 0;
}
- (void)refreshInteraction {
    [self reconcileInteraction];
    // Active-Space membership is asynchronous after ordering or switching Spaces.
    [self.visibilityTimer invalidate];
    __weak DeskodyNotchHost *weakSelf = self;
    self.visibilityTimer = [NSTimer scheduledTimerWithTimeInterval:.08 repeats:NO block:^(NSTimer *timer) {
        (void)timer;
        DeskodyNotchHost *host = weakSelf;
        host.visibilityTimer = nil;
        [host reconcileInteraction];
    }];
}
- (BOOL)layoutOnScreen:(NSScreen *)screen reset:(BOOL)reset {
    NSSize notchSize = dnNotchSize(screen);
    CGFloat width = MIN(464, screen.frame.size.width - 32);
    NSRect frame = NSMakeRect(NSMidX(screen.frame)-width/2, NSMaxY(screen.frame)-notchSize.height-dnCanvasHeight, width, notchSize.height+dnCanvasHeight);
    BOOL sameGeometry = self.screen && NSEqualSizes(self.notchSize, notchSize)
        && self.screen.safeAreaInsets.top == screen.safeAreaInsets.top
        && self.screen.backingScaleFactor == screen.backingScaleFactor
        && NSEqualRects(self.panel.frame, frame);
    self.screen = screen;
    if (sameGeometry && !reset) return NO;
    self.notchSize = notchSize;
    // Compact/expanded content is constrained to desktop-size displays; NSPanel has no webview.
    [self.panel setFrame:frame display:NO];
    [self.root setFrame:NSMakeRect(0, 0, width, self.notchSize.height+dnCanvasHeight)];
    self.shape.frame = self.root.bounds; self.clip.frame = self.root.bounds;
    CGFloat center = width/2;
    [self updateClosedRect];
    self.openedRect = NSMakeRect(12, 0, width-24, self.notchSize.height+[self playerHeight]);
    self.body.frame = NSMakeRect(12, self.notchSize.height+3, width-24, dnCanvasHeight-20);
    self.searchView.frame = self.rulesView.frame = self.body.frame;
    self.glow.frame = self.openedRect;
    CGFloat miniSize = MIN(22, self.notchSize.height-8);
    self.miniCover.frame = NSMakeRect(center-self.notchSize.width/2-29, (self.notchSize.height-miniSize)/2, miniSize, miniSize);
    // Center the waveform in the existing 36-point wing and align its thin edges.
    CGFloat backingScale = screen.backingScaleFactor;
    CGFloat barWidth = floor(1.5 * backingScale) / backingScale;
    CGFloat spacing = 3;
    CGFloat start = center + self.notchSize.width/2 + (36 - barWidth - (self.bars.count - 1)*spacing)/2;
    for (NSUInteger i=0; i<self.bars.count; i++) {
        CGFloat x = round((start + i*spacing) * backingScale) / backingScale;
        CALayer *bar = self.bars[i];
        bar.bounds = CGRectMake(0, 0, barWidth, dnBarHeight(0));
        bar.position = CGPointMake(x + barWidth/2, self.notchSize.height/2);
        bar.cornerRadius = barWidth/2;
    }
    self.collapse.frame = NSMakeRect(width-58, 3, 30, self.notchSize.height-5);
    self.search.frame = NSMakeRect(width-90, 3, 30, self.notchSize.height-5);
    self.flow.frame = NSMakeRect(28, 3, 30, self.notchSize.height-5);
    self.browse.frame = NSMakeRect(60, 3, 30, self.notchSize.height-5);
    [self setExpanded:NO animated:NO];
    return YES;
}
- (void)updateClosedRect {
    CGFloat wings = self.showNowPlaying ? 36 : 0;
    CGFloat height = self.notchSize.height + (self.showNowPlaying ? 2 : 0);
    CGFloat cameraHeight = self.screen.safeAreaInsets.top;
    if (cameraHeight > 0) {
        // The outline is centered on the path. Keep its outer edge on a backing
        // pixel boundary within the camera area, even at fractional point sizes.
        CGFloat scale = self.screen.backingScaleFactor;
        height = floor(cameraHeight * scale) / scale - self.shape.lineWidth / 2;
    }
    self.closedRect = NSMakeRect(self.root.bounds.size.width/2-self.notchSize.width/2-wings, 0,
        self.notchSize.width+wings*2, height);
}
- (void)updateCompactObservation {
    BOOL observe = self.enabled && self.showNowPlaying && !self.suspended && self.globalMonitor;
    if (!observe) { [self.compactTimer invalidate]; self.compactTimer = nil; return; }
    if (self.compactTimer) return;
    __weak DeskodyNotchHost *weakSelf = self;
    self.compactTimer = [NSTimer timerWithTimeInterval:5 repeats:YES block:^(NSTimer *timer) {
        (void)timer;
        DeskodyNotchHost *host = weakSelf;
        if (host.enabled && host.showNowPlaying && !host.suspended) {
            [host refreshAudio];
            host.callback("observeCompact", "", false);
        }
    }];
    self.compactTimer.tolerance = 1;
    [NSRunLoop.mainRunLoop addTimer:self.compactTimer forMode:NSRunLoopCommonModes];
    self.callback("observeCompact", "", false);
}
- (void)screenChanged:(NSNotification *)notification {
    if (!self.enabled || self.suspended) return;
    NSScreen *screen = nil;
    for (NSScreen *candidate in NSScreen.screens) if (candidate.safeAreaInsets.top > 0) { screen = candidate; break; }
    screen = screen ?: NSScreen.screens.firstObject;
    if (!screen) {
        [self stopInteraction]; [self setExpanded:NO animated:NO];
        self.screen = nil; [self hidePanel]; return;
    }
    if ([self layoutOnScreen:screen reset:notification == nil]) [self showPanel];
}
- (void)suspend:(NSNotification *)notification {
    [self.spaceTimer invalidate]; self.spaceTimer = nil;
    [self.visibilityTimer invalidate]; self.visibilityTimer = nil;
    self.suspended = YES; [self stopInteraction]; [self setExpanded:NO animated:NO]; [self hidePanel];
}
- (void)wake:(NSNotification *)notification { self.suspended = NO; [self screenChanged:nil]; }
- (void)spaceChanged:(NSNotification *)notification {
    [self.spaceTimer invalidate]; self.spaceTimer = nil;
    if (!self.enabled || self.suspended || !self.screen) return;
    // Keep the window and its shape in place, even if membership briefly changes.
    [self refreshInteraction];
    // WindowServer may still be completing its Space transition at notification time.
    __weak DeskodyNotchHost *weakSelf = self;
    self.spaceTimer = [NSTimer scheduledTimerWithTimeInterval:.65 repeats:NO block:^(NSTimer *timer) {
        (void)timer;
        DeskodyNotchHost *host = weakSelf;
        host.spaceTimer = nil;
        [host refreshInteraction];
    }];
}
- (void)accessibilityChanged:(NSNotification *)notification {
    self.reducedMotion = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    if (self.reducedMotion) [self finishArtworkAnimations];
    [self setExpanded:self.expanded animated:NO];
}
- (void)startInteraction {
    if (self.globalMonitor) return;
    __weak DeskodyNotchHost *weakSelf = self;
    NSEventMask mask = NSEventMaskMouseMoved | NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown;
    self.globalMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:mask handler:^(NSEvent *event) {
        DeskodyNotchHost *host = weakSelf;
        if (event.type == NSEventTypeLeftMouseDown || event.type == NSEventTypeRightMouseDown) {
            [host setExpanded:NO animated:YES];
        } else [host updatePointer:NSEvent.mouseLocation];
    }];
    self.localMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:mask handler:^NSEvent *(NSEvent *event) {
        DeskodyNotchHost *host = weakSelf;
        if ((event.type == NSEventTypeLeftMouseDown || event.type == NSEventTypeRightMouseDown) && event.window != host.panel)
            [host setExpanded:NO animated:YES];
        else [host updatePointer:NSEvent.mouseLocation];
        return event;
    }];
    [self updateCompactObservation];
    [self updateProgressObservation];
    if (self.expanded) [self updatePointer:NSEvent.mouseLocation];
}
- (void)stopInteraction {
    if (self.globalMonitor) [NSEvent removeMonitor:self.globalMonitor];
    if (self.localMonitor) [NSEvent removeMonitor:self.localMonitor];
    self.globalMonitor = nil; self.localMonitor = nil;
    [self.compactTimer invalidate]; self.compactTimer = nil;
    [self updateProgressObservation];
    [self.hoverTimer invalidate]; self.hoverTimer = nil;
    [self.closeTimer invalidate]; self.closeTimer = nil;
    [self syncBarsForSource:nil decorative:NO];
    self.panel.ignoresMouseEvents = YES;
}
- (NSPoint)localPoint:(NSPoint)global {
    return NSMakePoint(global.x-NSMinX(self.panel.frame), NSMaxY(self.panel.frame)-global.y);
}
- (BOOL)containsPointerOnScreen:(NSPoint)point {
    return self.screen && dnScreenContainsPointer(self.screen.frame, point);
}
- (BOOL)canHoverAt:(NSPoint)point {
    return [self containsPointerOnScreen:point]
        && NSPointInRect([self localPoint:point], NSInsetRect(self.closedRect, 0, -4))
        && NSEvent.pressedMouseButtons == 0;
}
- (void)updatePointer:(NSPoint)point {
    if (!self.enabled || self.suspended || ![self panelIsOnScreen]) return;
    self.lastPointer = point;
    NSPoint local = [self localPoint:point];
    BOOL sameScreen = [self containsPointerOnScreen:point];
    if (self.seek.dragging || (self.expanded && (self.drawer.holding || self.suggestions.holding))) return;
    if (self.expanded) {
        // Typing keeps the search open; Escape, a click elsewhere or lost focus closes it.
        BOOL retained = self.searching || (sameScreen && NSPointInRect(local, NSInsetRect(self.openedRect, -10, -8)));
        CGPathRef path = dnPath(self.openedRect);
        self.panel.ignoresMouseEvents = !sameScreen || !CGPathContainsPoint(path, NULL, local, false);
        CGPathRelease(path);
        [self.hoverTimer invalidate]; self.hoverTimer = nil;
        if (retained) { [self.closeTimer invalidate]; self.closeTimer = nil; }
        else if (!self.closeTimer) {
            __weak DeskodyNotchHost *weakSelf = self;
            self.closeTimer = [NSTimer scheduledTimerWithTimeInterval:.38 repeats:NO block:^(NSTimer *timer) {
        (void)timer;
                [weakSelf setExpanded:NO animated:YES];
            }];
        }
    } else {
        self.panel.ignoresMouseEvents = YES;
        // Do not activate from an adjacent display above the laptop or while dragging files.
        BOOL hovering = [self canHoverAt:point];
        if (!hovering) self.hoverSuppressed = NO;
        if (self.hoverSuppressed) return;
        if (!hovering) { [self.hoverTimer invalidate]; self.hoverTimer = nil; }
        else if (!self.hoverTimer) {
            __weak DeskodyNotchHost *weakSelf = self;
            self.hoverTimer = [NSTimer scheduledTimerWithTimeInterval:.14 repeats:NO block:^(NSTimer *timer) {
        (void)timer;
                DeskodyNotchHost *host = weakSelf;
                NSPoint pointer = NSEvent.mouseLocation;
                host.lastPointer = pointer;
                if (host.enabled && !host.suspended && [host panelIsOnScreen]
                    && !host.hoverSuppressed && [host canHoverAt:pointer]) [host setExpanded:YES animated:YES];
                host.hoverTimer = nil;
            }];
        }
    }
}
- (void)setExpanded:(BOOL)expanded animated:(BOOL)animated {
    [self.hoverTimer invalidate]; self.hoverTimer = nil;
    [self.closeTimer invalidate]; self.closeTimer = nil;
    if (!expanded) { [self.drawer cancelDrag]; [self releaseSearch]; self.showingRules = self.rulesView.active = NO; }
    BOOL changed = self.expanded != expanded;
    // The notch always opens with the player alone. Until then the drawer fades with it.
    if (changed && expanded) { [self.drawer closeAnimated:NO]; [self.suggestions begin]; }
    self.expanded = expanded;
    CGRect target = expanded ? self.openedRect : self.closedRect;
    CAShapeLayer *shapePresentation = (CAShapeLayer *)self.shape.presentationLayer;
    CGPathRef presented = shapePresentation.path ?: self.shape.path;
    CGRect start = presented ? CGPathGetBoundingBox(presented) : target;
    if (presented) {
        CGFloat ear = MIN(9, start.size.height*.25);
        start.origin.x += ear; start.size.width = MAX(0, start.size.width-ear*2);
    }
    BOOL geometryChanged = !CGRectEqualToRect(start, target);
    BOOL showBody = expanded && !self.searching && !self.showingRules;
    BOOL turned = showBody != (self.body.layer.opacity > 0) || self.searching != (self.searchView.layer.opacity > 0)
        || self.showingRules != (self.rulesView.layer.opacity > 0);
    BOOL animate = animated && (geometryChanged || turned) && !self.reducedMotion;
    // Read presentation values before replacing animations: hover reversals stay continuous.
    float shadowOpacity = shapePresentation ? shapePresentation.shadowOpacity : self.shape.shadowOpacity;
    CALayer *bodyPresentation = self.body.layer.presentationLayer;
    float bodyOpacity = bodyPresentation ? bodyPresentation.opacity : self.body.layer.opacity;
    CALayer *searchPresentation = self.searchView.layer.presentationLayer;
    float searchOpacity = self.searchView.hidden ? 0
        : searchPresentation ? searchPresentation.opacity : self.searchView.layer.opacity;
    CALayer *rulesPresentation = self.rulesView.layer.presentationLayer;
    float rulesOpacity = self.rulesView.hidden ? 0
        : rulesPresentation ? rulesPresentation.opacity : self.rulesView.layer.opacity;
    CALayer *compactPresentation = self.compact.layer.presentationLayer;
    float compactOpacity = compactPresentation ? compactPresentation.opacity : self.compact.layer.opacity;
    CGPathRef path = dnPath(target);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    self.shape.path = path; self.shape.shadowPath = path; self.clip.path = path;
    self.shape.shadowOpacity = expanded || self.screen.safeAreaInsets.top <= 0 ? .4 : 0;
    self.body.layer.opacity = showBody ? 1 : 0;
    [self.body setAccessibilityHidden:!showBody];
    self.searchView.layer.opacity = self.searching ? 1 : 0;
    self.searchView.hidden = !self.searching && !(animate && searchOpacity > 0);
    self.rulesView.layer.opacity = self.showingRules ? 1 : 0;
    self.rulesView.hidden = !self.showingRules && !(animate && rulesOpacity > 0);
    self.glow.opacity = expanded ? 1 : 0;
    self.compact.layer.opacity = !expanded && self.showNowPlaying ? 1 : 0;
    // hitTest:nil permits crossfading the decorative view above interactive controls.
    self.compact.hidden = !self.showNowPlaying;
    self.flow.hidden = self.collapse.hidden = !expanded;
    self.search.hidden = !expanded || ![self searchSource].length;
    self.browse.hidden = !expanded || ![self hasCollection];
    [CATransaction commit];
    if (animate) {
        NSMutableArray *values = [NSMutableArray new];
        for (NSUInteger i=0; i<=60; i++) {
            double t = (double)i/60;
            // Critically damped, zero initial velocity and no overshoot; a quiet landing.
            double progress = (1-exp(-8*t)*(1+8*t)) / (1-exp(-8)*9);
            CGRect r = CGRectMake(start.origin.x+(target.origin.x-start.origin.x)*progress, 0,
                start.size.width+(target.size.width-start.size.width)*progress,
                start.size.height+(target.size.height-start.size.height)*progress);
            CGPathRef step = dnPath(r); [values addObject:(__bridge id)step]; CGPathRelease(step);
        }
        CAKeyframeAnimation *morph = [CAKeyframeAnimation animationWithKeyPath:@"path"];
        // Resizing open content for search results is quicker than opening it.
        morph.values = values; morph.duration = !expanded ? .52 : changed ? .62 : .4;
        [self.shape addAnimation:morph forKey:@"morph"]; [self.clip addAnimation:morph forKey:@"morph"];
        CAKeyframeAnimation *shadow = [morph copy]; shadow.keyPath = @"shadowPath"; [self.shape addAnimation:shadow forKey:@"morphShadow"];
        CABasicAnimation *shadowFade = [CABasicAnimation animationWithKeyPath:@"shadowOpacity"];
        shadowFade.fromValue = @(shadowOpacity); shadowFade.toValue = @(self.shape.shadowOpacity);
        shadowFade.duration = morph.duration;
        shadowFade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.shape addAnimation:shadowFade forKey:@"shadowFade"];
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue = @(bodyOpacity); fade.toValue = showBody ? @1 : @0;
        fade.duration = showBody ? .32 : .18;
        fade.beginTime = CACurrentMediaTime() + (showBody && bodyOpacity < .01 ? .1 : 0);
        fade.fillMode = kCAFillModeBackwards;
        fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.body.layer addAnimation:fade forKey:@"reveal"];
        // The background only changes with the notch itself, not between player and search.
        if (changed) [self.glow addAnimation:fade forKey:@"reveal"];
        [self fadePage:self.searchView from:searchOpacity like:fade];
        [self fadePage:self.rulesView from:rulesOpacity like:fade];
        CABasicAnimation *wings = [CABasicAnimation animationWithKeyPath:@"opacity"];
        wings.fromValue = @(compactOpacity); wings.toValue = @(self.compact.layer.opacity);
        wings.duration = expanded ? .16 : .22;
        wings.beginTime = CACurrentMediaTime() + (!expanded && compactOpacity < .01 ? .26 : 0);
        wings.fillMode = kCAFillModeBackwards;
        wings.timingFunction = fade.timingFunction;
        [self.compact.layer addAnimation:wings forKey:@"reveal"];
    } else {
        [self.shape removeAllAnimations]; [self.clip removeAllAnimations];
        [self.body.layer removeAllAnimations]; [self.glow removeAllAnimations];
        [self.searchView.layer removeAllAnimations]; [self.rulesView.layer removeAllAnimations];
        [self.compact.layer removeAllAnimations];
    }
    CGPathRelease(path);
    [self updateProgressObservation];
    if (expanded) {
        if (changed && self.progressTimer) {
            self.lastObserve = NSDate.timeIntervalSinceReferenceDate;
            self.callback("observe", "", false);
        }
        [self updatePointer:self.lastPointer];
    } else self.panel.ignoresMouseEvents = YES;
    [self syncMedia];
}
// Moves a page to its new opacity and hides it once it is gone.
- (void)fadePage:(NSView *)page from:(float)opacity like:(CABasicAnimation *)reveal {
    BOOL shown = page.layer.opacity > 0;
    CABasicAnimation *fade = [reveal copy];
    fade.fromValue = @(opacity); fade.toValue = @(page.layer.opacity);
    fade.duration = shown ? .24 : .14;
    fade.beginTime = CACurrentMediaTime() + (shown && opacity < .01 ? .08 : 0);
    [CATransaction begin];
    __weak NSView *weakPage = page;
    [CATransaction setCompletionBlock:^{ if (weakPage.layer.opacity == 0) weakPage.hidden = YES; }];
    [page.layer addAnimation:fade forKey:@"reveal"];
    [CATransaction commit];
}
- (void)updateProgressObservation {
    if (!self.expanded || !self.globalMonitor) {
        [self.progressTimer invalidate]; self.progressTimer = nil;
        return;
    }
    if (self.progressTimer) return;
    __weak DeskodyNotchHost *weakSelf = self;
    self.progressTimer = [NSTimer timerWithTimeInterval:.12 repeats:YES block:^(NSTimer *timer) {
        (void)timer;
        DeskodyNotchHost *host = weakSelf;
        [host syncTimeline];
        if (NSDate.timeIntervalSinceReferenceDate-host.lastObserve > 2.5) {
            host.lastObserve = NSDate.timeIntervalSinceReferenceDate;
            host.callback("observe", "", false);
        }
    }];
    [NSRunLoop.mainRunLoop addTimer:self.progressTimer forMode:NSRunLoopCommonModes];
}
- (NSDictionary *)player {
    id player = self.snapshot[@"status"][@"player"];
    return [player isKindOfClass:NSDictionary.class] ? player : @{};
}
// Not while a command is on its way: that would dim every control and light it up again.
// `send` ignores a second command instead.
- (BOOL)controlsReady { return self.expanded && !self.searching && !self.showingRules; }
- (void)syncTimeline {
    NSDictionary *player = [self player];
    double now = NSDate.date.timeIntervalSince1970;
    if (self.pendingSeek) {
        NSDictionary *pending = self.pendingSeek;
        BOOL same = [pending[@"playerId"] isEqual:player[@"id"]] && [pending[@"trackId"] isEqual:player[@"trackId"]];
        BOOL confirmed = [player[@"sampledAt"] doubleValue] >= [pending[@"sentAt"] doubleValue]
            && [player[@"position"] isKindOfClass:NSNumber.class]
            && fabs([player[@"position"] doubleValue]-[pending[@"position"] doubleValue]) < 1.5;
        if (!same || confirmed || now-[pending[@"sentAt"] doubleValue] > 3) self.pendingSeek = nil;
    }
    id duration = self.seek.dragging ? @(self.seek.dragDuration) : self.pendingSeek[@"duration"] ?: player[@"duration"];
    id position = self.seek.dragging ? @(self.seek.doubleValue) : self.pendingSeek[@"position"] ?: player[@"position"];
    BOOL valid = [duration isKindOfClass:NSNumber.class] && [position isKindOfClass:NSNumber.class]
        && isfinite([duration doubleValue]) && [duration doubleValue] > 0 && isfinite([position doubleValue]);
    if (!self.seek.dragging) {
        double value = valid ? [position doubleValue] : 0;
        id sampledAt = self.pendingSeek[@"sentAt"] ?: player[@"sampledAt"];
        if (valid && [player[@"playing"] isEqual:@YES] && [sampledAt isKindOfClass:NSNumber.class])
            value += MAX(0, MIN(15, now-[sampledAt doubleValue]));
        self.seek.minValue = 0;
        self.seek.maxValue = valid ? MAX(0, [duration doubleValue]-.05) : 1;
        self.seek.doubleValue = MAX(0, MIN(self.seek.maxValue, value));
        self.seek.playerID = dnText(player[@"id"]); self.seek.trackID = dnText(player[@"trackId"]);
        self.seek.enabled = [self controlsReady] && valid && [player[@"canSeek"] boolValue];
    }
    self.back.enabled = self.forward.enabled = [self controlsReady] && valid && [player[@"canSeek"] boolValue];
    self.elapsed.stringValue = valid ? dnTime(self.seek.doubleValue) : @"—:—";
    id labelDuration = self.seek.dragging ? (self.seek.dragDisplayDuration > 0 ? @(self.seek.dragDisplayDuration) : duration)
        : self.pendingSeek[@"displayDuration"] ?: player[@"displayDuration"] ?: duration;
    self.duration.stringValue = [labelDuration isKindOfClass:NSNumber.class] && [labelDuration doubleValue] > 0
        ? dnTime(ceil([labelDuration doubleValue])) : @"—:—";
    [self.seek setAccessibilityLabel:dnL(self.snapshot, @"Oynatma konumu")];
    [self.seek setAccessibilityValueDescription:[NSString stringWithFormat:@"%@ / %@", self.elapsed.stringValue, self.duration.stringValue]];
}
- (void)syncMedia {
    NSDictionary *player = [self player], *status = self.snapshot[@"status"] ?: @{};
    BOOL playing = [player[@"playing"] isEqual:@YES];
    // Only for a notch that is shown.
    BOOL suggests = (self.enabled || self.expanded) && [self.snapshot[@"hasSuggestions"] isEqual:@YES];
    self.suggestions.active = [self controlsReady];
    self.suggestions.canQueue = [player[@"canQueue"] isEqual:@YES];
    [self.suggestions offerFor:suggests ? dnText(player[@"id"]) : nil inUse:self.expanded];
    [self syncTitle];
    self.play.image = [dnSymbol(playing ? @"pause.fill" : @"play.fill") imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:24 weight:NSFontWeightSemibold]];
    [self.play setAccessibilityLabel:dnL(self.snapshot, playing ? @"Müziği duraklat" :
        ([status[@"mediaInterrupted"] boolValue] ? @"Bu sefer devam et" : @"Müziği çal"))];
    [self.previous setAccessibilityLabel:dnL(self.snapshot, @"Önceki parça")];
    [self.next setAccessibilityLabel:dnL(self.snapshot, @"Sonraki parça")];
    [self.collapse setAccessibilityLabel:dnL(self.snapshot, @"Notch’u küçült")];
    BOOL manualPause = [status[@"manualOverride"] boolValue];
    BOOL stayQuiet = !manualPause && [status[@"mediaInterrupted"] boolValue] && [player[@"canPause"] boolValue];
    self.resume.image = dnSymbol(stayQuiet ? @"speaker.slash" : @"arrow.counterclockwise");
    [self.resume setAccessibilityLabel:dnL(self.snapshot, stayQuiet ? @"Sessiz kal" : @"Otomasyona dön")];
    [self.back setAccessibilityLabel:dnL(self.snapshot, @"10 saniye geri")];
    [self.forward setAccessibilityLabel:dnL(self.snapshot, @"10 saniye ileri")];
    self.back.toolTip = self.back.accessibilityLabel; self.forward.toolTip = self.forward.accessibilityLabel;
    self.collapse.toolTip = self.collapse.accessibilityLabel;
    self.previous.toolTip = self.previous.accessibilityLabel; self.next.toolTip = self.next.accessibilityLabel;
    self.resume.toolTip = self.resume.accessibilityLabel;
    self.play.enabled = [self controlsReady] && [player[playing ? @"canPause" : @"canPlay"] boolValue];
    self.previous.enabled = [self controlsReady] && [player[@"canPrevious"] boolValue];
    self.next.enabled = [self controlsReady] && [player[@"canNext"] boolValue];
    BOOL enabled = [self.snapshot[@"settings"][@"enabled"] boolValue];
    self.resume.hidden = !enabled || (!manualPause && !stayQuiet);
    self.resume.enabled = [self controlsReady] && enabled;
    NSString *context = @"";
    for (NSDictionary *rule in self.snapshot[@"settings"][@"rules"]) if ([rule[@"id"] isEqual:status[@"activeRule"]]) { context = dnText(rule[@"name"]); break; }
    if (!context.length) context = dnL(self.snapshot, enabled ? @"Aktif kural yok" : @"Otomasyon kapalı");
    self.contextLabel.stringValue = self.contextLabel.toolTip = context;
    self.contextLabel.hidden = self.contextIcon.hidden = !enabled;
    // Each page closes with the button that opened it.
    self.flow.image = dnSymbol(self.showingRules ? @"xmark" : enabled ? @"waveform.circle.fill" : @"waveform.circle");
    self.flow.toolTip = self.showingRules ? dnL(self.snapshot, @"Kuralları kapat")
        : [NSString stringWithFormat:@"%@ · %@", dnL(self.snapshot, @"Akış kontrolü"), context];
    [self.flow setAccessibilityLabel:self.flow.toolTip];
    // The heart needs an answer from the player; the pin needs music it can start again.
    BOOL liked = [player[@"liked"] isEqual:@YES];
    self.like.hidden = ![player[@"liked"] isKindOfClass:NSNumber.class];
    self.like.enabled = [self controlsReady];
    self.like.image = dnSymbol(liked ? @"heart.fill" : @"heart");
    self.like.contentTintColor = liked ? [NSColor colorWithRed:1 green:.38 blue:.47 alpha:1] : NSColor.whiteColor;
    self.like.toolTip = dnL(self.snapshot, liked ? @"Beğeniyi geri al" : @"Şarkıyı beğen");
    [self.like setAccessibilityLabel:self.like.toolTip];
    self.save.hidden = ![player[@"canSave"] isEqual:@YES];
    self.save.enabled = [self controlsReady];
    self.save.toolTip = dnL(self.snapshot, @"Listeye kaydet");
    [self.save setAccessibilityLabel:self.save.toolTip];
    NSDictionary *keep = [status[@"keep"] isKindOfClass:NSDictionary.class] ? status[@"keep"] : nil;
    BOOL kept = [keep[@"kept"] isEqual:@YES];
    // A rule only does something while flow control is on.
    self.keep.hidden = !keep || ![self.snapshot[@"settings"][@"enabled"] isEqual:@YES];
    self.keep.enabled = [self controlsReady] && !kept;
    self.keep.image = dnSymbol(kept ? @"pin.fill" : @"pin");
    NSString *keepTitle = dnText(keep[@"music"][@"title"]);
    self.keep.toolTip = kept ? dnL(self.snapshot, @"Bu uygulamada hep bu çalıyor")
        : keepTitle.length ? [NSString stringWithFormat:@"%@: %@", dnL(self.snapshot, @"Bu uygulamada hep bunu çal"), keepTitle]
        : dnL(self.snapshot, @"Bu uygulamada hep bunu çal");
    [self.keep setAccessibilityLabel:self.keep.toolTip];
    [self syncDrawer];
    [self layoutContext];
    // Both are dimmed while off. Hidden unless the player reports them.
    BOOL shuffling = [player[@"shuffle"] isEqual:@YES];
    self.shuffle.hidden = ![player[@"shuffle"] isKindOfClass:NSNumber.class];
    self.shuffle.enabled = [self controlsReady];
    self.shuffle.contentTintColor = shuffling ? NSColor.whiteColor : [NSColor colorWithWhite:1 alpha:.45];
    self.shuffle.toolTip = dnL(self.snapshot, shuffling ? @"Karıştırmayı kapat" : @"Karıştırmayı aç");
    [self.shuffle setAccessibilityLabel:self.shuffle.toolTip];
    NSString *repeat = dnText(player[@"repeat"]), *nextRepeat = [self nextRepeat];
    self.repeat.hidden = !repeat.length;
    self.repeat.enabled = [self controlsReady];
    self.repeat.image = dnSymbol([repeat isEqual:@"one"] ? @"repeat.1" : @"repeat");
    self.repeat.contentTintColor = [repeat isEqual:@"off"] ? [NSColor colorWithWhite:1 alpha:.45] : NSColor.whiteColor;
    self.repeat.toolTip = dnL(self.snapshot, [nextRepeat isEqual:@"all"] ? @"Listeyi tekrarla"
        : [nextRepeat isEqual:@"one"] ? @"Bu şarkıyı tekrarla" : @"Tekrarı kapat");
    [self.repeat setAccessibilityLabel:self.repeat.toolTip];
    NSString *error = self.localError ?: dnText(status[@"error"]);
    BOOL noticed = !error.length && self.notice.length;
    self.errorLabel.stringValue = noticed ? self.notice : error;
    self.errorLabel.textColor = noticed ? [NSColor colorWithWhite:1 alpha:.75] : [NSColor colorWithRed:1 green:.66 blue:.55 alpha:1];
    self.errorLabel.frame = NSMakeRect(24, [self playerHeight] + 2, noticed && self.undoable ? 312 : 394, 28);
    self.undo.hidden = !noticed || !self.undoable;
    self.undo.enabled = [self controlsReady];
    self.undo.title = dnL(self.snapshot, @"Geri al");
    // The text ends where the other right-hand labels do; the hover shape surrounds it evenly.
    CGFloat undoText = ceil([self.undo.title sizeWithAttributes:@{NSFontAttributeName:self.undo.font}].width);
    self.undo.frame = NSMakeRect(NSMaxX(self.duration.frame) - 2 - undoText - 10, [self playerHeight] - 1.5, undoText + 20, 20);
    self.errorLabel.toolTip = self.errorLabel.stringValue;
    if (self.searching && ![self searchSource].length) { [self endSearch]; return; }
    self.searchView.busy = self.choosing && self.busy;
    self.searchView.canQueue = [player[@"canQueue"] isEqual:@YES];
    self.searchView.library = self.snapshot[@"library"];
    BOOL browsing = self.searching && self.searchView.browsing, searching = self.searching && !browsing;
    self.search.hidden = !self.expanded || ![self searchSource].length;
    self.search.image = dnSymbol(searching ? @"xmark" : @"magnifyingglass");
    self.search.toolTip = dnL(self.snapshot, !searching ? @"Müzik ara" : self.saving ? @"Liste seçimini kapat" : @"Aramayı kapat");
    [self.search setAccessibilityLabel:self.search.toolTip];
    self.browse.hidden = !self.expanded || ![self hasCollection];
    self.browse.image = dnSymbol(browsing ? @"xmark" : @"books.vertical");
    self.browse.toolTip = dnL(self.snapshot, browsing ? @"Kitaplığı kapat" : @"Kitaplık");
    [self.browse setAccessibilityLabel:self.browse.toolTip];
    [self syncRules];
    [self updateOpenedHeightAnimated:NO];
    [self updateArtwork:dnText(player[@"artwork"])];
    [self.cover setAccessibilityLabel:dnL(self.snapshot, @"Albüm kapağı")];
    BOOL animate = playing && self.showNowPlaying && !self.expanded && !self.reducedMotion && self.enabled
        && !self.suspended && self.globalMonitor && [self panelIsOnScreen];
    BOOL live = [self.snapshot[@"settings"][@"notchLiveAudio"] isEqual:@YES];
    NSString *source = animate && live ? dnAudioSource(self.snapshot[@"settings"], status) : nil;
    [self syncBarsForSource:source decorative:animate && !live];
    [self syncTimeline];
}
- (void)updateArtwork:(NSString *)artwork {
    if ([artwork isEqual:self.artworkSource]) return;
    self.artworkSource = artwork;
    if ([artwork isEqual:self.displayedArtwork]) {
        [self.artworkTimer invalidate]; self.artworkTimer = nil;
        return;
    }
    // Artwork is delivered separately from track metadata. Keep the outgoing
    // cover and tint through brief gaps, with one deadline even across skips.
    __weak DeskodyNotchHost *weakSelf = self;
    if (self.displayedArtwork.length && !self.artworkTimer) {
        if (self.enabled && !self.suspended && [self panelIsOnScreen]) {
            self.artworkTimer = [NSTimer timerWithTimeInterval:dnArtworkGrace repeats:NO block:^(NSTimer *timer) {
                (void)timer;
                [weakSelf presentArtwork:NULL tint:nil source:@""];
            }];
            [NSRunLoop.mainRunLoop addTimer:self.artworkTimer forMode:NSRunLoopCommonModes];
        } else [self presentArtwork:NULL tint:nil source:@""];
    }
    if (!artwork.length) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        CGImageRef image = dnCoverImage(artwork);
        if (!image) return;
        NSColor *tint = dnCoverTint(image);
        id thumbnail = CFBridgingRelease(image);
        dispatch_async(dispatch_get_main_queue(), ^{
            DeskodyNotchHost *host = weakSelf;
            if ([host.artworkSource isEqual:artwork])
                [host presentArtwork:(__bridge CGImageRef)thumbnail tint:tint source:artwork];
        });
    });
}
- (void)finishArtworkAnimations {
    [self.cover finishArtworkAnimation];
    [self.miniCover finishArtworkAnimation];
    for (CALayer *bar in self.bars) [bar removeAnimationForKey:@"artworkTint"];
}
- (void)presentArtwork:(CGImageRef)image tint:(NSColor *)tint source:(NSString *)source {
    [self.artworkTimer invalidate]; self.artworkTimer = nil;
    if ([source isEqual:self.displayedArtwork]) return;
    self.displayedArtwork = source;

    BOOL animate = self.enabled && !self.suspended
        && !self.reducedMotion && [self panelIsOnScreen];
    BOOL animateCompact = animate && !self.expanded && self.showNowPlaying;
    CAMediaTimingFunction *timing = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [self.cover showImage:image animated:animate && self.expanded timing:timing];
    [self.miniCover showImage:image animated:animateCompact timing:timing];

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    NSColor *color = tint ?: dnDefaultBarColor();
    for (CALayer *bar in self.bars) {
        if (!animateCompact) [bar removeAnimationForKey:@"artworkTint"];
        if (CGColorEqualToColor(bar.backgroundColor, color.CGColor)) continue;
        id from = (__bridge id)(bar.presentationLayer ?: bar).backgroundColor;
        bar.backgroundColor = color.CGColor;
        if (animateCompact) {
            CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"backgroundColor"];
            fade.fromValue = from;
            fade.toValue = (__bridge id)color.CGColor;
            fade.duration = dnArtworkFade;
            fade.timingFunction = timing;
            [bar addAnimation:fade forKey:@"artworkTint"];
        }
    }
    [CATransaction commit];
}
- (void)drawLevels:(DNLevels)levels {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (NSUInteger i = 0; i < DNBandCount; ++i) {
        CALayer *bar = self.bars[i];
        CGRect bounds = bar.bounds;
        CGFloat height = dnBarHeight(levels.band[i]);
        if (bounds.size.height != height) {
            bounds.size.height = height;
            bar.bounds = bounds;
        }
    }
    [CATransaction commit];
}
- (void)syncBarsForSource:(NSString *)source decorative:(BOOL)decorative {
    if (self.audio && ![source isEqual:self.audio.sourceBundle]) {
        [self.audio stop]; self.audio = nil;
        [self setAudioActive:NO];
    }
    if (decorative != self.visualizing) {
        self.visualizing = decorative;
        for (NSUInteger i = 0; i < self.bars.count; ++i) {
            CALayer *bar = self.bars[i];
            [bar removeAnimationForKey:@"playing"];
            if (decorative) {
                // Stagger the peaks and phases to give the decorative mode its own rhythm.
                CGFloat peak = .53 + .08*((i*3)%5);
                CAKeyframeAnimation *pulse = [CAKeyframeAnimation animationWithKeyPath:@"bounds.size.height"];
                pulse.values = @[@(dnBarHeight(.06)), @(dnBarHeight(peak)), @(dnBarHeight(.19)),
                    @(dnBarHeight(peak*.67)), @(dnBarHeight(.06))];
                pulse.duration = .7 + .09*(i%4);
                pulse.repeatCount = HUGE_VALF;
                pulse.timeOffset = .08*i;
                [bar addAnimation:pulse forKey:@"playing"];
            }
        }
    }
    if (!source.length || self.audio) return;
    self.audio = [[DeskodyNotchAudio alloc] initWithSourceBundle:source];
    if (!self.audio) return;
    [self refreshAudio];
}
- (void)refreshAudio {
    __weak DeskodyNotchHost *weakSelf = self;
    [self.audio refresh:^(BOOL active) {
        [weakSelf setAudioActive:active];
    }];
}
- (void)setAudioActive:(BOOL)active {
    if (!active) {
        [self.audioTimer invalidate]; self.audioTimer = nil;
        [self drawLevels:(DNLevels){0}];
        return;
    }
    if (self.audioTimer) return;
    __weak DeskodyNotchHost *weakSelf = self;
    self.audioTimer = [NSTimer timerWithTimeInterval:1.0/60 repeats:YES block:^(NSTimer *timer) {
        (void)timer;
        DeskodyNotchHost *host = weakSelf;
        [host drawLevels:host.audio.levels];
    }];
    [NSRunLoop.mainRunLoop addTimer:self.audioTimer forMode:NSRunLoopCommonModes];
}
- (void)applySnapshot:(NSDictionary *)snapshot {
    BOOL showNowPlaying = ![snapshot[@"settings"][@"notchNowPlaying"] isEqual:@NO];
    BOOL compactChanged = showNowPlaying != self.showNowPlaying;
    self.showNowPlaying = showNowPlaying;
    BOOL showFullscreen = [snapshot[@"settings"][@"notchFullscreen"] boolValue];
    BOOL fullscreenChanged = showFullscreen != self.showFullscreen;
    self.showFullscreen = showFullscreen;
    self.snapshot = snapshot;
    if (compactChanged) [self updateClosedRect];
    if (fullscreenChanged) {
        // WindowServer retains fullscreen eligibility on an existing NSPanel even after
        // collectionBehavior changes. Recreate only the window; keep its content and
        // shared service state. This also applies the preference in the current Space.
        [self stopInteraction];
        [self setExpanded:NO animated:NO];
        DeskodyNotchPanel *old = self.panel;
        NSRect frame = old.frame;
        [self hidePanel];
        old.contentView = nil;
        [self createPanelWithFrame:frame];
        self.panel.contentView = self.root;
        [old close];
    }
    BOOL enabled = ![snapshot[@"settings"][@"notchEnabled"] isEqual:@NO];
    self.reducedMotion = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    if (enabled != self.enabled) {
        self.enabled = enabled;
        if (enabled) [self screenChanged:nil];
        else {
            [self.spaceTimer invalidate]; self.spaceTimer = nil;
            [self.visibilityTimer invalidate]; self.visibilityTimer = nil;
            [self stopInteraction]; [self setExpanded:NO animated:NO]; [self hidePanel];
        }
    } else if (fullscreenChanged) {
        [self showPanel];
    } else if (compactChanged) {
        [self updateCompactObservation];
        [self setExpanded:self.expanded animated:YES];
    }
    [self syncMedia];
}
- (void)send:(NSString *)action payload:(NSString *)payload enabled:(BOOL)enabled {
    if (self.busy) return;
    self.busy = YES; self.localError = nil; [self syncMedia];
    self.callback(action.UTF8String, payload.UTF8String ?: "", enabled);
}
- (void)transport:(NSString *)kind slider:(DeskodyNotchSlider *)slider {
    NSMutableDictionary *action = [@{@"kind":kind} mutableCopy];
    NSString *pid = dnText([self player][@"id"]);
    if (slider) { pid = slider.playerID ?: @""; action[@"trackId"] = slider.trackID ?: @""; action[@"position"] = @(slider.doubleValue); }
    [self transport:action player:pid];
}
- (void)transport:(NSDictionary *)action player:(NSString *)player {
    [self send:@"transport" payload:dnJSON(@{@"playerId":player, @"action":action}) enabled:NO];
}
// Off, the whole list, one song. Some players do not report the last one.
- (NSString *)nextRepeat {
    NSDictionary *player = [self player];
    if ([player[@"repeat"] isEqual:@"off"]) return @"all";
    return [player[@"repeat"] isEqual:@"all"] && [player[@"canRepeatOne"] isEqual:@YES] ? @"one" : @"off";
}
- (void)repeatPressed:(id)sender {
    [self transport:@{@"kind":@"repeat", @"mode":[self nextRepeat]} player:dnText([self player][@"id"])];
}
- (void)shufflePressed:(id)sender {
    NSDictionary *player = [self player];
    [self transport:@{@"kind":@"shuffle", @"on":[player[@"shuffle"] isEqual:@YES] ? @NO : @YES} player:dnText(player[@"id"])];
}
- (BOOL)sendFromSearch:(NSString *)action payload:(NSString *)payload enabled:(BOOL)enabled {
    if (self.busy) return NO;
    self.searchCommand = YES;
    [self send:action payload:payload enabled:enabled];
    return YES;
}
- (void)likePressed:(id)sender {
    NSDictionary *player = [self player];
    [self send:@"like" payload:dnJSON(@{@"playerId":dnText(player[@"id"]), @"trackId":dnText(player[@"trackId"]),
        @"liked":[player[@"liked"] isEqual:@YES] ? @NO : @YES}) enabled:NO];
}
- (void)savePressed:(id)sender {
    if (self.busy) return;
    NSDictionary *player = [self player];
    self.saving = @{@"playerId":dnText(player[@"id"]), @"trackId":dnText(player[@"trackId"])};
    [self beginSearchForSong:dnText(player[@"track"]) browsing:NO];
}
- (void)backPressed:(id)sender { [self skip:-10]; }
- (void)forwardPressed:(id)sender { [self skip:10]; }
- (void)skip:(double)seconds {
    [self syncTimeline];
    if (!self.forward.enabled || self.seek.dragging) return;
    self.seek.doubleValue = MAX(0, MIN(self.seek.maxValue, self.seek.doubleValue + seconds));
    [self seekChanged:self.seek];
}
- (void)keepPressed:(id)sender { if (self.busy) return; [self showNotice:nil]; [self send:@"keep" payload:nil enabled:NO]; }
- (void)undoPressed:(id)sender { if (self.busy) return; [self showNotice:nil]; [self send:@"undoKeep" payload:nil enabled:NO]; }
- (void)showNotice:(NSString *)notice { [self showNotice:notice undoable:NO]; }
- (void)showNotice:(NSString *)notice undoable:(BOOL)undoable {
    self.undoable = undoable;
    [self.noticeTimer invalidate]; self.noticeTimer = nil;
    self.notice = notice;
    if (notice) {
        __weak DeskodyNotchHost *weakSelf = self;
        self.noticeTimer = [NSTimer timerWithTimeInterval:8 repeats:NO block:^(NSTimer *timer) {
            (void)timer;
            [weakSelf showNotice:nil];
        }];
        [NSRunLoop.mainRunLoop addTimer:self.noticeTimer forMode:NSRunLoopCommonModes];
        NSAccessibilityPostNotificationWithUserInfo(self.panel, NSAccessibilityAnnouncementRequestedNotification,
            @{NSAccessibilityAnnouncementKey: notice, NSAccessibilityPriorityKey: @(NSAccessibilityPriorityMedium)});
    }
    [self syncMedia];
}
- (void)previousPressed:(id)sender { [self transport:@"previous" slider:nil]; }
- (void)nextPressed:(id)sender { [self transport:@"next" slider:nil]; }
// Shows where a seek is going until the player reports that it got there.
- (void)holdSeek:(DeskodyNotchSlider *)slider {
    self.pendingSeek = @{@"playerId":slider.playerID, @"trackId":slider.trackID,
        @"position":@(slider.doubleValue), @"duration":@(slider.maxValue+.05),
        @"displayDuration":slider.dragDisplayDuration > 0 ? @(slider.dragDisplayDuration)
            : [self player][@"displayDuration"] ?: @(slider.maxValue+.05),
        @"sentAt":@(NSDate.date.timeIntervalSince1970)};
}
- (void)seekChanged:(DeskodyNotchSlider *)slider {
    if (slider.dragging) { [self syncTimeline]; return; }
    NSDictionary *player = [self player];
    if (![slider.playerID isEqual:player[@"id"]] || ![slider.trackID isEqual:player[@"trackId"]]) {
        [self syncTimeline]; return;
    }
    [self holdSeek:slider];
    if (self.busy) { self.seekAgain = YES; [self syncTimeline]; return; }
    [self transport:@"seek" slider:slider];
}
- (void)playPressed:(id)sender { [self send:[[self player][@"playing"] isEqual:@YES] ? @"pause" : @"play" payload:nil enabled:NO]; }
- (void)flowPressed:(id)sender { [self showRules:!self.showingRules]; }
- (void)resumePressed:(id)sender {
    NSDictionary *status = self.snapshot[@"status"];
    BOOL stayQuiet = [status[@"mediaInterrupted"] boolValue] && ![status[@"manualOverride"] boolValue];
    [self send:stayQuiet ? @"pause" : @"resumeAutomation" payload:nil enabled:NO];
}
- (void)openPressed:(id)sender { [self setExpanded:NO animated:NO]; self.callback("open", "", false); }
- (void)searchPressed:(id)sender {
    if (!self.searching) { [self beginSearch]; return; }
    if (!self.searchView.browsing) { [self endSearch]; return; }
    // From the library; a command from there still ends in that view.
    if (self.busy) return;
    [self.searchView resetForSource:[self searchSource]];
    [self syncMedia];
}
- (void)browsePressed:(id)sender {
    if (self.searching && self.searchView.browsing) { [self endSearch]; return; }
    if (!self.searching) { [self beginSearchForSong:nil browsing:YES]; return; }
    // From the search or the playlist choice; a command from there still ends in that view.
    if (self.busy) return;
    self.saving = nil;
    [self.searchView resetForCollectionOf:[self searchSource]];
    [self syncMedia];
}
- (void)finishCommand:(NSString *)error {
    if (error) [self.toggles removeAllObjects];
    // Flipped again meanwhile: that change still has to be sent.
    else if (self.toggling && self.toggles[self.toggling].boolValue == self.toggled) [self.toggles removeObjectForKey:self.toggling];
    self.toggling = nil;
    [self endCommand:error];
    [self sendToggle];
}
- (void)endCommand:(NSString *)error {
    BOOL chose = self.choosing, searched = self.searchCommand, again = self.seekAgain;
    self.seekAgain = NO;
    self.busy = self.choosing = self.searchCommand = NO;
    if (error) self.pendingSeek = nil;
    if (self.editing) { self.editing = NO; [self.drawer finishEdit:!error]; }
    [self.suggestions finishPlay];
    if (self.queueing) {
        self.queueing = NO;
        if (!error) { [self.drawer reload]; [self showNotice:dnL(self.snapshot, @"Sıraya eklendi")]; }
    }
    if (chose && self.searching) {
        self.searchView.busy = NO;
        if (error) { [self.searchView showError:error]; return; }
        [self endSearch];
        if (self.savedNotice) [self showNotice:self.savedNotice];
        return;
    }
    // Closed before the song was saved.
    if (chose && !error && self.savedNotice) [self showNotice:self.savedNotice];
    if (searched && self.searching) {
        [self.searchView finishCommand:error];
        [self syncMedia];
        return;
    }
    self.localError = error;
    [self syncMedia];
    if (!again || error) return;
    if (self.pendingSeek && self.seek.enabled) [self seekChanged:self.seek]; else self.pendingSeek = nil;
}
- (void)collapsePressed:(id)sender {
    self.hoverSuppressed = YES;
    [self setExpanded:NO animated:YES];
}
- (void)stop {
    [self.spaceTimer invalidate]; self.spaceTimer = nil;
    [self.visibilityTimer invalidate]; self.visibilityTimer = nil;
    [self.noticeTimer invalidate]; self.noticeTimer = nil;
    self.enabled = NO;
    [self releaseSearch];
    [self stopInteraction];
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];
    [self hidePanel]; [self.panel close];
}
@end

static DeskodyNotchHost *notchHost;
static NSLock *notchLock;
static NSDictionary *notchSnapshot;
static BOOL notchDeliveryScheduled;
static void dnInitialize(void) { static dispatch_once_t once; dispatch_once(&once, ^{ notchLock = [NSLock new]; }); }
bool deskody_notch_create(DeskodyMenuAction callback) {
    if (!NSThread.isMainThread || !callback || notchHost) return false;
    dnInitialize();
    notchHost = [DeskodyNotchHost new]; notchHost.callback = callback;
    [notchLock lock]; NSDictionary *snapshot = notchSnapshot; [notchLock unlock];
    if (snapshot) [notchHost applySnapshot:snapshot];
    return true;
}
void deskody_notch_snapshot(const char *json) {
    if (!json) return;
    dnInitialize();
    @autoreleasepool {
        NSData *data = [NSData dataWithBytes:json length:strlen(json)];
        id snapshot = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (![snapshot isKindOfClass:NSDictionary.class]) return;
        [notchLock lock]; notchSnapshot = snapshot;
        BOOL schedule = !notchDeliveryScheduled; notchDeliveryScheduled = YES; [notchLock unlock];
        if (schedule) dispatch_async(dispatch_get_main_queue(), ^{
            [notchLock lock]; NSDictionary *latest = notchSnapshot; notchDeliveryScheduled = NO; [notchLock unlock];
            if (notchHost) [notchHost applySnapshot:latest];
        });
    }
}
void deskody_notch_result(const char *error) {
    @autoreleasepool {
        NSString *message = error ? [NSString stringWithUTF8String:error] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ [notchHost finishCommand:message]; });
    }
}
void deskody_notch_search(const char *json) {
    if (!json) return;
    @autoreleasepool {
        id payload = [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:json length:strlen(json)] options:0 error:nil];
        if (![payload isKindOfClass:NSDictionary.class]) return;
        dispatch_async(dispatch_get_main_queue(), ^{ [notchHost.searchView receive:payload]; });
    }
}
void deskody_notch_drawer(const char *json) {
    if (!json) return;
    @autoreleasepool {
        id payload = [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:json length:strlen(json)] options:0 error:nil];
        if (![payload isKindOfClass:NSDictionary.class]) return;
        dispatch_async(dispatch_get_main_queue(), ^{ [notchHost.drawer receive:payload]; });
    }
}
void deskody_notch_suggestions(const char *json) {
    if (!json) return;
    @autoreleasepool {
        id payload = [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:json length:strlen(json)] options:0 error:nil];
        if (![payload isKindOfClass:NSDictionary.class]) return;
        dispatch_async(dispatch_get_main_queue(), ^{ [notchHost.suggestions receive:payload]; });
    }
}
void deskody_notch_kept(const char *message) {
    if (!message) return;
    @autoreleasepool {
        NSString *notice = [NSString stringWithUTF8String:message];
        dispatch_async(dispatch_get_main_queue(), ^{ [notchHost showNotice:notice undoable:YES]; });
    }
}
void deskody_notch_hide(void) { if (NSThread.isMainThread) [notchHost setExpanded:NO animated:NO]; }
void deskody_notch_destroy(void) {
    if (!NSThread.isMainThread) return;
    [notchHost stop]; notchHost = nil;
}
