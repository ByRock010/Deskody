#import <QuartzCore/QuartzCore.h>
#import "status_panel.h"

static const CGFloat dsRadius = 12;

// Above the tray library's own view, which would open its fallback menu.
@interface DeskodyStatusTarget : NSView
@property(weak) DeskodyStatusPanel *owner;
@end
@implementation DeskodyStatusTarget
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)mouseDown:(NSEvent *)event { [self.owner toggle]; }
- (void)rightMouseDown:(NSEvent *)event { [self.owner toggle]; }
- (void)mouseUp:(NSEvent *)event {}
- (void)rightMouseUp:(NSEvent *)event {}
@end

@interface DeskodyStatusPanel () <NSWindowDelegate>
@property(strong) NSStatusItem *item;
@property(strong) NSView *content;
@property(strong) NSScrollView *scroll;
@property(strong) DeskodyStatusTarget *target;
@property(strong) id localMonitor;
@property(strong) id globalMonitor;
@property NSTimeInterval dismissedAt;
@property(readwrite) BOOL visible;
@end
@implementation DeskodyStatusPanel
- (instancetype)initWithStatusItem:(NSStatusItem *)item content:(NSView *)content {
    if (!(self = [super init])) return nil;
    _item = item;
    _content = content;
    _panel = [[DeskodyNotchPanel alloc] initWithContentRect:content.frame
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
    _panel.title = @"Deskody";
    _panel.acceptsKeyboard = YES;
    _panel.releasedWhenClosed = NO;
    _panel.floatingPanel = YES;
    _panel.hidesOnDeactivate = NO;
    _panel.becomesKeyOnlyIfNeeded = NO;
    _panel.level = NSPopUpMenuWindowLevel;
    _panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary
        | NSWindowCollectionBehaviorTransient | NSWindowCollectionBehaviorIgnoresCycle;
    // NSProcessInfo instead of @available: Rust links the final executable.
    if ([NSProcessInfo.processInfo isOperatingSystemAtLeastVersion:(NSOperatingSystemVersion){13, 0, 0}]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
        _panel.collectionBehavior |= NSWindowCollectionBehaviorCanJoinAllApplications;
#pragma clang diagnostic pop
    }
    _panel.opaque = NO;
    _panel.backgroundColor = NSColor.clearColor;
    _panel.hasShadow = YES;
    _panel.movable = NO;
    _panel.animationBehavior = NSWindowAnimationBehaviorNone;
    _panel.acceptsMouseMovedEvents = YES;
    _panel.delegate = self;
    NSVisualEffectView *background = [[NSVisualEffectView alloc] initWithFrame:content.frame];
    background.material = NSVisualEffectMaterialMenu;
    background.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    background.state = NSVisualEffectStateActive;
    // A mask, unlike a corner radius, also shapes the blur and the shadow.
    CGFloat side = dsRadius * 2 + 1;
    background.maskImage = [NSImage imageWithSize:NSMakeSize(side, side) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [NSColor.blackColor setFill];
        [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:dsRadius yRadius:dsRadius] fill];
        return YES;
    }];
    background.maskImage.capInsets = NSEdgeInsetsMake(dsRadius, dsRadius, dsRadius, dsRadius);
    background.maskImage.resizingMode = NSImageResizingModeStretch;
    _scroll = [[NSScrollView alloc] initWithFrame:background.bounds];
    _scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _scroll.drawsBackground = NO;
    _scroll.automaticallyAdjustsContentInsets = NO;
    _scroll.verticalScrollElasticity = NSScrollElasticityNone;
    _scroll.horizontalScrollElasticity = NSScrollElasticityNone;
    _scroll.documentView = content;
    [background addSubview:_scroll];
    _panel.contentView = background;

    NSStatusBarButton *button = item.button;
    item.menu = nil;
    _target = [[DeskodyStatusTarget alloc] initWithFrame:button.bounds];
    _target.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _target.owner = self;
    [_target setAccessibilityElement:NO];
    [button addSubview:_target];
    // VoiceOver presses the button itself.
    button.target = self;
    button.action = @selector(toggle);
    return self;
}
- (BOOL)isHeld { return self.holding && self.holding(); }
// The icon on the screen.
- (NSRect)anchor {
    NSStatusBarButton *button = self.item.button;
    return [button.window convertRectToScreen:[button convertRect:button.bounds toView:nil]];
}
- (void)layout {
    NSRect anchor = [self anchor];
    NSScreen *screen = self.item.button.window.screen ?: NSScreen.mainScreen ?: NSScreen.screens.firstObject;
    if (!screen) return;
    NSRect area = screen.visibleFrame;
    NSSize size = self.content.frame.size;
    // The icon has no place of its own while the menu bar is full. Then the corner below it is used.
    if (!NSIntersectsRect(anchor, screen.frame) || NSMidY(anchor) < NSMidY(screen.frame))
        anchor = NSMakeRect(NSMaxX(area), NSMaxY(area), 0, 0);
    CGFloat top = NSMinY(anchor) - 2;
    CGFloat height = MIN(size.height, MAX(100, top - NSMinY(area) - 8));
    CGFloat x = MAX(NSMinX(area) + 8, MIN(NSMinX(anchor) - 4, NSMaxX(area) - size.width - 8));
    NSRect frame = NSMakeRect(floor(x), floor(top - height), size.width, height);
    if (!NSEqualRects(frame, self.panel.frame)) {
        [self.panel setFrame:frame display:self.visible];
        [self.panel invalidateShadow];
    }
}
- (void)toggle {
    if (self.visible) { [self hide]; return; }
    // The click on the icon that has just closed the panel must not open it again.
    if (NSProcessInfo.processInfo.systemUptime - self.dismissedAt < .25) return;
    [self show];
}
- (void)show {
    if (self.visible) return;
    self.visible = YES;
    if (self.onOpen) self.onOpen();
    [self layout];
    [self.content scrollPoint:NSZeroPoint];
    [self observe];
    [self.panel makeKeyAndOrderFront:nil];
    [self.panel makeFirstResponder:nil];
    __weak DeskodyStatusPanel *weakSelf = self;
    [self.item.button highlight:YES];
    // VoiceOver's press ends with the button's own highlight, a moment later.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 150 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        [weakSelf.item.button highlight:weakSelf.visible];
    });
}
- (void)hide {
    if (!self.visible) return;
    self.visible = NO;
    self.dismissedAt = NSProcessInfo.processInfo.systemUptime;
    [self stopObserving];
    [self.panel orderOut:nil];
    [self.item.button highlight:NO];
    if (self.onClose) self.onClose();
}
- (void)dismiss { if (![self isHeld]) [self hide]; }
- (void)dismissFor:(NSNotification *)notification { [self dismiss]; }
- (void)released { if (self.visible && !self.panel.keyWindow) [self dismiss]; }
- (void)windowDidResignKey:(NSNotification *)notification { [self dismiss]; }
- (void)observe {
    __weak DeskodyStatusPanel *weakSelf = self;
    NSEventMask mouse = NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown;
    self.localMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:mouse | NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
        DeskodyStatusPanel *host = weakSelf;
        if (event.type == NSEventTypeKeyDown) return event.window == host.panel && host.onKey && host.onKey(event) ? nil : event;
        // The icon's own click arrives at its view.
        if (event.window != host.panel && event.window != host.item.button.window) [host dismiss];
        return event;
    }];
    // Only the mouse, which needs no permission.
    self.globalMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:mouse handler:^(NSEvent *event) {
        (void)event;
        if (!NSPointInRect(NSEvent.mouseLocation, [weakSelf anchor])) [weakSelf dismiss];
    }];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(dismissFor:)
        name:NSApplicationDidChangeScreenParametersNotification object:nil];
    for (NSNotificationName name in @[NSWorkspaceActiveSpaceDidChangeNotification, NSWorkspaceDidActivateApplicationNotification,
        NSWorkspaceWillSleepNotification]) [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self
            selector:@selector(dismissFor:) name:name object:nil];
}
- (void)stopObserving {
    if (self.localMonitor) [NSEvent removeMonitor:self.localMonitor];
    if (self.globalMonitor) [NSEvent removeMonitor:self.globalMonitor];
    self.localMonitor = self.globalMonitor = nil;
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];
}
- (void)destroy {
    [self hide];
    [self stopObserving];
    self.panel.delegate = nil;
    [self.target removeFromSuperview];
    self.item.button.target = nil;
    self.item.button.action = NULL;
    [self.panel close];
}
@end
