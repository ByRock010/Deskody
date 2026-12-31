#import "native-notch-audio.m"
#define DeskodyNotchAudio FixtureNotchAudio
#import "../src-tauri/native/notch_shared.m"
#import "../src-tauri/native/notch.m"
#import "../src-tauri/native/notch_search.m"
#import "../src-tauri/native/notch_rules.m"
#import "../src-tauri/native/notch_drawer.m"
#import "../src-tauri/native/notch_suggestions.m"
#undef DeskodyNotchAudio
#import <ApplicationServices/ApplicationServices.h>
static void check(BOOL ok, NSString *message) {
    if (!ok) { fprintf(stderr, "FAIL: %s\n", message.UTF8String); exit(1); }
    printf("PASS: %s\n", message.UTF8String); fflush(stdout);
}
static NSMutableDictionary *fixture;
static NSDictionary *lastTransport;
static BOOL failNext;
static NSUInteger mediaCommands;
static NSDictionary *lastSearch;
static NSUInteger searches;
static NSString *lastTarget;
static NSDictionary *lastSave;
static NSMutableArray<NSString *> *switched;
static NSString *coverFixture(void);
static void reply(NSDictionary *payload) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    deskody_notch_search([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding].UTF8String);
}
static NSDictionary *object(const char *payload) {
    return [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:payload length:strlen(payload)] options:0 error:nil];
}
static NSMutableDictionary *earlier(NSString *kind, NSString *title, NSString *artist, NSUInteger index) {
    return [@{@"kind":kind, @"title":title, @"artist":artist,
        @"url":[NSString stringWithFormat:@"https://music.youtube.com/watch?v=earlier%lu", (unsigned long)index]} mutableCopy];
}
static BOOL reaches(NSView *button) {
    NSView *hit = [notchHost.root hitTest:[button convertPoint:NSMakePoint(NSMidX(button.bounds), NSMidY(button.bounds)) toView:notchHost.root.superview]];
    return hit == button || [hit isDescendantOf:button];
}
static void answerSearch(NSDictionary *search) {
    BOOL lists = [search[@"kind"] isEqual:@"playlist"];
    NSMutableArray *tracks = [NSMutableArray new];
    for (NSUInteger i = 0; i < (lists ? 3 : 8); i++) [tracks addObject:@{
        @"kind":lists ? @"playlist" : @[@"video", @"track", @"album", @"playlist"][i % 4],
        @"title":[NSString stringWithFormat:lists ? @"Night playlist %lu" : @"Night Drive %lu", (unsigned long)i + 1],
        @"artist":lists ? @"Deskody" : @"Chromatic City",
        @"url":[NSString stringWithFormat:@"https://music.youtube.com/%@=%lu", lists ? @"playlist?list" : @"watch?v", (unsigned long)i]}];
    // Covers may overtake the results they belong to.
    reply(@{@"request":search[@"request"], @"urls":@[tracks[0][@"url"], tracks[1][@"url"]], @"artwork":coverFixture()});
    reply(@{@"request":search[@"request"], @"tracks":tracks});
}
static void publish(void) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:fixture options:0 error:nil];
    deskody_notch_snapshot([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding].UTF8String);
}
static void action(const char *name, const char *payload, bool enabled) {
    NSString *kind = [NSString stringWithUTF8String:name];
    if ([kind isEqual:@"observe"] || [kind isEqual:@"observeCompact"]) return;
    check(![kind isEqual:@"open"], @"media interaction never opens the main application");
    if ([kind isEqual:@"search"]) {
        lastSearch = [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:payload length:strlen(payload)] options:0 error:nil];
        searches++;
        answerSearch(lastSearch);
        return;
    }
    if ([kind isEqual:@"playlists"]) {
        NSDictionary *asked = object(payload);
        check([asked[@"trackId"] isEqual:fixture[@"status"][@"player"][@"trackId"]] && [asked[@"playerId"] length], @"playlists are asked for the song on screen");
        reply(@{@"request":@([asked[@"request"] unsignedIntegerValue] - 1), @"error":@"late answer"});
        reply(@{@"request":asked[@"request"], @"playlists":@[@{@"id":@"PLdone", @"title":@"Road trip", @"saved":@YES},
            @{@"id":@"PLstudy", @"title":@"Ders Çalış", @"saved":@NO}, @{@"id":@"PLrun", @"title":@"Running", @"saved":@NO}]});
        return;
    }
    if ([kind isEqual:@"collection"]) {
        NSUInteger request = [object(payload)[@"request"] unsignedIntegerValue];
        NSMutableArray *items = [NSMutableArray new];
        for (NSArray *item in @[@[@"playlist", @"Liked music", @"", @"Auto playlist", @"LM"], @[@"playlist", @"Gece Çalışması", @"Alex", @"24 tracks", @"PLstudy"],
            @[@"album", @"Quiet Harbor", @"Example Trio", @"2019", @"OLAKharbor"], @[@"playlist", @"Pixel Themes", @"Sample Composer", @"31 tracks", @"PLpixel"],
            @[@"playlist", @"Road Trip", @"Alex", @"58 tracks", @"PLroad"], @[@"album", @"Northern Tales", @"Demo Orchestra", @"2015", @"OLAKnorth"],
            @[@"playlist", @"Morning Run", @"Alex", @"40 tracks", @"PLrun"]])
            [items addObject:@{@"kind":item[0], @"title":item[1], @"artist":item[2], @"detail":item[3],
                @"url":[@"https://music.youtube.com/playlist?list=" stringByAppendingString:item[4]]}];
        reply(@{@"request":@(request - 1), @"error":@"late answer"});
        reply(@{@"request":@(request), @"collection":items});
        reply(@{@"request":@(request), @"urls":@[items[1][@"url"], items[2][@"url"]], @"artwork":coverFixture()});
        return;
    }
    if ([kind isEqual:@"savePlaylist"]) lastSave = object(payload);
    if ([kind isEqual:@"playTarget"]) {
        lastTarget = object(payload)[@"url"];
        check([[object(payload).allKeys sortedArrayUsingSelector:@selector(compare:)] isEqual:@[@"artist", @"kind", @"title", @"url"]],
            @"a chosen result carries exactly what is remembered about it");
        check(notchHost.searchView.busy, @"a chosen result shows progress until it starts");
    } else mediaCommands++;
    BOOL failed = failNext; failNext = NO;
    if (!failed) {
        if ([kind isEqual:@"transport"]) {
            NSData *data = [[NSString stringWithUTF8String:payload] dataUsingEncoding:NSUTF8StringEncoding];
            lastTransport = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSString *mode = lastTransport[@"action"][@"kind"];
            if ([mode isEqual:@"repeat"]) fixture[@"status"][@"player"][@"repeat"] = lastTransport[@"action"][@"mode"];
            if ([mode isEqual:@"shuffle"]) {
                check(CFGetTypeID((__bridge CFTypeRef)lastTransport[@"action"][@"on"]) == CFBooleanGetTypeID(), @"shuffle is sent as a JSON boolean, which Rust requires");
                fixture[@"status"][@"player"][@"shuffle"] = lastTransport[@"action"][@"on"];
            }
            if ([mode isEqual:@"seek"]) fixture[@"status"][@"player"][@"position"] = lastTransport[@"action"][@"position"];
        }
        if ([kind isEqual:@"pause"]) fixture[@"status"][@"player"][@"playing"] = @NO;
        if ([kind isEqual:@"enabled"]) fixture[@"settings"][@"enabled"] = @(enabled);
        if ([kind isEqual:@"rule"]) {
            NSString *identifier = [NSString stringWithUTF8String:payload];
            if (!switched) switched = [NSMutableArray new];
            [switched addObject:[NSString stringWithFormat:@"%@:%d", identifier, enabled]];
            for (NSMutableDictionary *rule in fixture[@"settings"][@"rules"]) if ([rule[@"id"] isEqual:identifier]) rule[@"enabled"] = @(enabled);
        }
        if ([kind isEqual:@"like"]) {
            check(CFGetTypeID((__bridge CFTypeRef)object(payload)[@"liked"]) == CFBooleanGetTypeID(), @"a like is sent as a JSON boolean, which Rust requires");
            check([object(payload)[@"trackId"] isEqual:fixture[@"status"][@"player"][@"trackId"]], @"a like names the track on screen");
            fixture[@"status"][@"player"][@"liked"] = object(payload)[@"liked"];
        }
        if ([kind isEqual:@"keep"]) {
            fixture[@"status"][@"keep"][@"kept"] = @YES;
            deskody_notch_kept("Visual Studio Code will now play: Deep Focus · Deskody");
        }
        if ([kind isEqual:@"undoKeep"]) fixture[@"status"][@"keep"][@"kept"] = @NO;
        if ([kind isEqual:@"favorite"]) fixture[@"library"][@"favorites"] = enabled ? @[object(payload)] : @[];
        if ([kind isEqual:@"clearRecents"]) fixture[@"library"][@"recents"] = @[];
        if ([kind isEqual:@"queue"]) lastTarget = [NSString stringWithUTF8String:payload];
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60*NSEC_PER_MSEC), dispatch_get_global_queue(QOS_CLASS_DEFAULT,0), ^{
        if (!failed) publish();
        deskody_notch_result(failed ? "Test: save failed" : NULL);
    });
}
static NSString *coverDataURI(NSImage *image) {
    NSBitmapImageRep *bitmap = [NSBitmapImageRep imageRepWithData:image.TIFFRepresentation];
    NSData *png = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    return [@"data:image/png;base64," stringByAppendingString:[png base64EncodedStringWithOptions:0]];
}
static NSString *coverFixture(void) {
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(200,200)];
    [image lockFocus];
    NSGradient *gradient = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithRed:.18 green:.12 blue:.36 alpha:1]
        endingColor:[NSColor colorWithRed:.88 green:.48 blue:.32 alpha:1]];
    [gradient drawInRect:NSMakeRect(0,0,200,200) angle:60];
    [[NSColor colorWithWhite:1 alpha:.7] setStroke];
    for (NSUInteger i=0; i<7; i++) {
        NSBezierPath *circle = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(40+i*6,40+i*6,120-i*12,120-i*12)];
        circle.lineWidth = 1; [circle stroke];
    }
    [@"NIGHT DRIVE" drawAtPoint:NSMakePoint(23,170) withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:16 weight:NSFontWeightBold], NSForegroundColorAttributeName:NSColor.whiteColor}];
    [image unlockFocus];
    return coverDataURI(image);
}
static NSString *tealCoverFixture(void) {
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(24,24)];
    [image lockFocus];
    [[NSColor colorWithSRGBRed:.04 green:.35 blue:.4 alpha:1] setFill];
    NSRectFill(NSMakeRect(0,0,24,24));
    [image unlockFocus];
    return coverDataURI(image);
}
static NSMutableDictionary *ruleFixture(NSString *name, NSArray *apps, BOOL pause, NSInteger priority) {
    NSMutableArray *value = [NSMutableArray new];
    for (NSString *app in apps) [value addObject:@{@"id":app, @"name":app}];
    return [@{@"id":name, @"name":name, @"enabled":@NO, @"priority":@(priority), @"action":@{@"kind":pause ? @"pause" : @"play"},
        @"matcher":@{@"kind":@"apps", @"value":value}} mutableCopy];
}
static NSColor *barTint(void) {
    return [[NSColor colorWithCGColor:notchHost.bars.firstObject.backgroundColor] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
}
static void capture(NSString *path) {
    NSBitmapImageRep *image = [notchHost.root bitmapImageRepForCachingDisplayInRect:notchHost.root.bounds];
    [notchHost.root cacheDisplayInRect:notchHost.root.bounds toBitmapImageRep:image];
    [[image representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES];
}
static void checkCollapsedEdge(void) {
    CGFloat cameraHeight = notchHost.screen.safeAreaInsets.top;
    if (cameraHeight <= 0) {
        check(notchHost.shape.shadowOpacity > 0, @"the virtual notch retains its shadow");
        return;
    }
    CGFloat scale = notchHost.screen.backingScaleFactor;
    CGFloat pathBottom = CGRectGetMaxY(CGPathGetPathBoundingBox(notchHost.shape.path));
    CGFloat paintedBottom = pathBottom + notchHost.shape.lineWidth / 2;
    CGFloat pixelAlignedEdge = floor(cameraHeight * scale) / scale;
    check(fabs(paintedBottom - pixelAlignedEdge) < .01 && notchHost.shape.shadowOpacity == 0,
        @"collapsed fill and outline meet the camera safe-area edge without casting a shadow below it");
}
static void move(NSPoint global) {
    CGFloat top = NSMaxY(NSScreen.screens.firstObject.frame);
    CGWarpMouseCursorPosition(CGPointMake(global.x, top-global.y));
    [notchHost updatePointer:global];
}
static void typeCommand(SEL command) {
    [notchHost.searchView control:notchHost.searchView.field
        textView:(NSTextView *)notchHost.searchView.field.currentEditor doCommandBySelector:command];
}
static NSPoint inside(void) {
    return NSMakePoint(NSMidX(notchHost.panel.frame), NSMaxY(notchHost.panel.frame)-notchHost.notchSize.height-100);
}
@interface NotchTest : NSObject <NSApplicationDelegate>
@property NSInteger stage;
@property pid_t foreground;
@property pid_t expected;
@property NSPoint originalPointer;
@property(strong) NSTimer *timer;
@end
// A panel that also belongs to desktop Spaces slides away with them during a swipe.
static void checkOverlayMembership(NSString *message) {
    if (!notchHost.overlaySpace) return;
    NSArray *membership = CFBridgingRelease(dnOverlayAPI.copyMembership(dnOverlayAPI.connection(), 0xf,
        (__bridge CFArrayRef)@[@(notchHost.panel.windowNumber)]));
    check([membership isEqual:@[@(notchHost.overlaySpace)]],
        [NSString stringWithFormat:@"%@ (overlay=%llu spaces=%@)", message, notchHost.overlaySpace,
            [membership componentsJoinedByString:@","]]);
}
@implementation NotchTest
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    testBands();
    NSRect displays[] = { NSMakeRect(0,0,1280,800), NSMakeRect(0,0,1512,982), NSMakeRect(0,0,1728,1117),
        NSMakeRect(-1920,0,1920,1080), NSMakeRect(0,982,2560,1440), NSMakeRect(1512,-1200,3840,2160) };
    for (NSUInteger i=0; i<sizeof(displays)/sizeof(displays[0]); i++) {
        NSRect frame = displays[i];
        NSPoint edge = NSMakePoint(NSMidX(frame),NSMaxY(frame));
        check(dnScreenContainsPointer(frame,edge)
            && !dnScreenContainsPointer(frame,NSMakePoint(edge.x,edge.y+1))
            && !dnScreenContainsPointer(frame,NSMakePoint(NSMinX(frame)-1,edge.y)),
            [NSString stringWithFormat:@"top-edge hover respects display size and origin %@",NSStringFromRect(frame)]);
    }
    self.foreground = NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
    if (self.expected) check(self.foreground == self.expected, @"external fullscreen fixture is active");
    check(self.foreground != NSProcessInfo.processInfo.processIdentifier, @"another app is active before notch launch");
    self.originalPointer = NSEvent.mouseLocation;
    // A user may already be hovering the real notch when this fixture starts.
    NSScreen *screen = NSScreen.screens.firstObject;
    move(NSMakePoint(NSMidX(screen.frame), NSMinY(screen.frame)+80));
    NSDictionary *data = @{
        @"settings":@{@"enabled":@YES,@"notchEnabled":@YES,@"notchFullscreen":@NO,@"language":@"en",@"rules":@[@{@"id":@"study",@"name":@"Deep work"}]},
        @"status":@{@"activeRule":@"study",@"manualOverride":@NO,@"player":@{
            @"id":@"browser:music.youtube.com",@"name":@"YouTube Music",@"trackId":@"track-a",@"track":@"Night Drive",@"artist":@"Chromatic City",
            @"artwork":coverFixture(),@"duration":@212,@"position":@34,@"playing":@YES,@"sampledAt":@(NSDate.date.timeIntervalSince1970),
            @"canSeek":@YES,@"canNext":@YES,@"canPrevious":@YES,@"canPause":@YES,@"canPlay":@YES}},
        @"searchSource":@"YouTube Music",
        @"translations":[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:@"locales/en.json"] options:0 error:nil]
    };
    fixture = [NSJSONSerialization JSONObjectWithData:[NSJSONSerialization dataWithJSONObject:data options:0 error:nil] options:NSJSONReadingMutableContainers error:nil];
    publish();
    check(deskody_notch_create(action), @"native notch created");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 850*NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (self.expected) {
            check(!notchHost.panel.onActiveSpace && !notchHost.globalMonitor && !notchHost.compactTimer && !notchHost.visualizing,
                [NSString stringWithFormat:@"fullscreen is hidden while its preference is off, with no mouse monitoring or animation (active=%d visible=%d monitor=%d timer=%d animation=%d)",
                    notchHost.panel.onActiveSpace, notchHost.panel.visible, notchHost.globalMonitor != nil, notchHost.compactTimer != nil, notchHost.visualizing]);
            DeskodyNotchPanel *old = notchHost.panel;
            NSView *content = notchHost.root;
            fixture[@"settings"][@"notchFullscreen"] = @YES;
            [notchHost applySnapshot:fixture];
            check(notchHost.panel != old && notchHost.panel.contentView == content,
                @"fullscreen eligibility recreates the window while retaining media views");
        } else if (!notchHost.panel.onActiveSpace) {
            // The owner may already be using a fullscreen app when this test starts.
            check(!notchHost.globalMonitor && !notchHost.compactTimer, @"the current fullscreen Space hides the notch while its preference is off");
            fixture[@"settings"][@"notchFullscreen"] = @YES;
            [notchHost applySnapshot:fixture];
        } else {
            check(notchHost.panel.visible, @"the notch shows on desktop Spaces without the fullscreen preference");
        }
    });
    self.timer = [NSTimer scheduledTimerWithTimeInterval:.6 target:self selector:@selector(step:) userInfo:nil repeats:YES];
    self.timer.fireDate = [NSDate dateWithTimeIntervalSinceNow:1.7];
}
- (void)step:(NSTimer *)timer {
    check(NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier == self.foreground,
        [NSString stringWithFormat:@"notch preserves foreground application (expected %d, actual %d)",
            self.foreground, NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier]);
    switch (self.stage++) {
        case 0: {
            check([notchHost panelIsOnScreen], @"notch visible in current Space");
            if (getenv("DESKODY_TEST_REQUIRE_OVERLAY") && notchHost.showFullscreen)
                check(notchHost.overlaySpace != 0, @"fullscreen notch joins its own stationary overlay Space");
            checkOverlayMembership(@"first presentation belongs only to the overlay Space");
            check(!notchHost.expanded && notchHost.panel.ignoresMouseEvents && !notchHost.progressTimer, @"collapsed notch passes clicks through and has no fast timer");
            check(notchHost.globalMonitor && notchHost.localMonitor && notchHost.compactTimer, @"mouse-only observation installed without keyboard hooks");
            check(fabs(NSMidX(notchHost.panel.frame)-NSMidX(notchHost.screen.frame)) < .1, @"notch centered on its screen in points");
            check(fabs(NSMaxY(notchHost.panel.frame)-NSMaxY(notchHost.screen.frame)) < .01,
                @"panel reaches the physical screen top without menu-bar clamping");
            check(![notchHost canHoverAt:NSMakePoint(NSMidX(notchHost.screen.frame), NSMaxY(notchHost.screen.frame)+1)],
                @"pointer on adjacent display above cannot trigger hover");
            check(notchHost.body.frame.origin.y > notchHost.notchSize.height, @"expanded media stays below camera safe area");
            checkCollapsedEdge();
            CALayer *firstBar = notchHost.bars.firstObject, *lastBar = notchHost.bars.lastObject;
            CGFloat rightWing = NSMidX(notchHost.root.bounds) + notchHost.notchSize.width/2;
            check(notchHost.bars.count == 7 && firstBar.bounds.size.width <= 1.5
                && firstBar.bounds.size.height == 1.5 && firstBar.position.x > rightWing
                && lastBar.position.x + lastBar.bounds.size.width/2 < NSMaxX(notchHost.closedRect),
                @"seven narrow bars have a dot-sized resting shape within the compact wing");
            NSColor *tint = barTint();
            check(tint.redComponent > tint.greenComponent + .15, @"resting waveform uses the warm artwork tint");
            capture(@"/tmp/deskody-notch-compact.png");
            check(!notchHost.audio && !notchHost.audioTimer, @"legacy settings never request audio access");
            fixture[@"settings"][@"notchLiveAudio"] = @YES;
            fixture[@"settings"][@"provider"] = @"system";
            fixture[@"settings"][@"targetPlayer"] = @"browser:music.youtube.com";
            fixture[@"settings"][@"browserBridge"] = @YES;
            fixture[@"settings"][@"notchBrowser"] = @"chrome";
            fixture[@"status"][@"bridgeConnected"] = @YES;
            [notchHost applySnapshot:fixture];
            if ([NSProcessInfo.processInfo isOperatingSystemAtLeastVersion:(NSOperatingSystemVersion){14,2,0}]) {
                FixtureNotchAudio *meter = notchHost.audio;
                [notchHost.audioTimer fire];
                check(meter && notchHost.audioTimer && ![notchHost.bars[0] animationForKey:@"playing"]
                    && notchHost.audioTimer.timeInterval < .02
                    && notchHost.bars[3].bounds.size.height > notchHost.bars[0].bounds.size.height,
                    @"live heights replace the decorative loop");
                [notchHost syncMedia];
                check(notchHost.audio == meter, @"repeated snapshots preserve the active meter");
                notchHost.reducedMotion = YES;
                [notchHost syncMedia];
                check(meter.didStop && !notchHost.audioTimer && notchHost.bars[3].bounds.size.height == 1.5,
                    @"Reduce Motion disposes live audio and resets the bars");
                notchHost.reducedMotion = NO;
                [notchHost syncMedia];
                fixture[@"status"][@"player"][@"playing"] = @NO;
                [notchHost applySnapshot:fixture];
                check(!notchHost.audio && !notchHost.audioTimer, @"pause stops capture and display updates");
                fixture[@"status"][@"player"][@"playing"] = @YES;
                [notchHost applySnapshot:fixture];
            }
            move(NSMakePoint(NSMidX(notchHost.screen.frame),NSMaxY(notchHost.screen.frame)));
            check(!notchHost.expanded, @"hover delay prevents accidental expansion");
            break;
        }
        case 1: {
            check(!notchHost.audio && !notchHost.audioTimer, @"expansion releases the compact meter");
            check(notchHost.expanded && notchHost.progressTimer && !notchHost.panel.ignoresMouseEvents, @"hover expands native controls without activation");
            move(inside());
            check(notchHost.seek.enabled && notchHost.next.enabled && notchHost.previous.enabled, @"media capabilities enable native controls");
            check(notchHost.cover.artwork.sublayers.lastObject.contents && notchHost.cover.artwork.opacity == 1
                && NSEqualSizes(notchHost.cover.artwork.bounds.size, NSMakeSize(56, 56))
                && NSEqualSizes(notchHost.miniCover.artwork.bounds.size, notchHost.miniCover.bounds.size),
                @"both cover sizes display the same decoded artwork locally");
            check(notchHost.openedRect.size.height-notchHost.notchSize.height <= 172, @"expanded layout is vertically compact");
            check(notchHost.shape.shadowOpacity > 0, @"expanded controls retain their shadow");
            CAKeyframeAnimation *morph = (CAKeyframeAnimation *)[notchHost.shape animationForKey:@"morph"];
            check(morph.duration >= .6, @"opening uses a gentle animation duration");
            CGRect first = CGPathGetBoundingBox((__bridge CGPathRef)morph.values.firstObject);
            CGRect last = CGPathGetBoundingBox((__bridge CGPathRef)morph.values.lastObject);
            BOOL bounded = YES;
            for (id value in morph.values) {
                CGRect frame = CGPathGetBoundingBox((__bridge CGPathRef)value);
                bounded &= frame.size.height >= first.size.height-.01 && frame.size.height <= last.size.height+.01;
            }
            check(bounded, @"opening geometry never overshoots");
            capture(@"/tmp/deskody-notch-expanded.png");
            NSPoint nextPoint = [notchHost.next convertPoint:NSMakePoint(18,17) toView:notchHost.root.superview];
            NSView *hit = [notchHost.root hitTest:nextPoint];
            check(hit == notchHost.next || [hit isDescendantOf:notchHost.next], @"expanded controls receive real AppKit hit testing");
            [notchHost.next performClick:nil];
            break;
        }
        case 2:
            check([lastTransport[@"action"][@"kind"] isEqual:@"next"] && [lastTransport[@"playerId"] isEqual:@"browser:music.youtube.com"], @"next targets selected player");
            [notchHost.previous performClick:nil];
            break;
        case 3:
            check([lastTransport[@"action"][@"kind"] isEqual:@"previous"], @"previous routes through shared transport");
            fixture[@"status"][@"player"][@"playing"] = @NO;
            [notchHost applySnapshot:fixture];
            fixture[@"status"][@"player"][@"duration"] = @171.237097;
            [notchHost applySnapshot:fixture];
            check([notchHost.duration.stringValue isEqual:@"2:52"] && fabs(notchHost.seek.maxValue-171.187097)<.0001,
                @"total time rounds up without extending the actual native seek range");
            fixture[@"status"][@"player"][@"duration"] = @240.15;
            fixture[@"status"][@"player"][@"displayDuration"] = @240;
            [notchHost applySnapshot:fixture];
            check([notchHost.duration.stringValue isEqual:@"4:00"] && fabs(notchHost.seek.maxValue-240.1)<.0001,
                @"provider total label is separate from fractional seek duration");
            [fixture[@"status"][@"player"] removeObjectForKey:@"displayDuration"];
            fixture[@"status"][@"player"][@"duration"] = @212;
            [notchHost applySnapshot:fixture];
            notchHost.seek.dragDuration = 212;
            notchHost.seek.dragging = YES;
            notchHost.seek.doubleValue = 211;
            fixture[@"status"][@"player"][@"duration"] = @999;
            [notchHost seekChanged:notchHost.seek];
            check(mediaCommands == 2 && [notchHost.elapsed.stringValue isEqual:@"3:31"] && [notchHost.duration.stringValue isEqual:@"3:32"],
                @"near-end dragging previews stable elapsed/total labels without sending transport commands");
            fixture[@"status"][@"player"][@"duration"] = @212;
            notchHost.seek.dragging = NO;
            notchHost.seek.doubleValue = 75;
            [notchHost seekChanged:notchHost.seek];
            fixture[@"status"][@"player"][@"position"] = @5;
            [notchHost syncTimeline];
            check([notchHost.elapsed.stringValue isEqual:@"1:15"], @"pending seek never snaps back to a stale snapshot");
            fixture[@"status"][@"player"][@"position"] = @75;
            fixture[@"status"][@"player"][@"sampledAt"] = @(NSDate.date.timeIntervalSince1970);
            [notchHost syncTimeline];
            check(!notchHost.pendingSeek, @"fresh seek acknowledgement releases the preview");
            break;
        case 4:
            check([lastTransport[@"action"][@"trackId"] isEqual:@"track-a"] && [lastTransport[@"action"][@"position"] doubleValue] == 75, @"seek carries captured track identity and seconds");
            check([notchHost.elapsed.stringValue isEqual:@"1:15"] && [fixture[@"status"][@"player"][@"playing"] isEqual:@NO], @"paused seeking keeps music paused");
            check(notchHost.expanded && notchHost.flow.enabled && !notchHost.busy,
                [NSString stringWithFormat:@"flow control ready after seek completion (expanded=%d, enabled=%d, busy=%d, pointer=%@, actual=%@)",
                    notchHost.expanded, notchHost.flow.enabled, notchHost.busy,
                    NSStringFromPoint(notchHost.lastPointer), NSStringFromPoint(NSEvent.mouseLocation)]);
            [notchHost.flow performClick:nil];
            check(notchHost.showingRules, @"the button in the header opens flow control and the rules");
            failNext = YES; [notchHost.rulesView.flow performClick:nil];
            break;
        case 5:
            check(!notchHost.busy && [fixture[@"settings"][@"enabled"] isEqual:@YES] && [notchHost.rulesView.message containsString:@"save failed"], @"failed quick action retains committed state and shows error");
            [notchHost.rulesView.flow performClick:nil];
            break;
        case 6: {
            check([fixture[@"settings"][@"enabled"] isEqual:@NO], @"flow toggle commits through service action");
            [notchHost.flow performClick:nil];
            check(!notchHost.showingRules && notchHost.contextLabel.hidden && notchHost.openedRect.size.height == notchHost.notchSize.height + 148,
                @"the same button returns to the player, which has no rule row while flow control is off");
            NSPoint p = inside(); move(NSMakePoint(p.x+400,p.y-100));
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100*NSEC_PER_MSEC),dispatch_get_main_queue(),^{ move(p); });
            break;
        }
        case 7: {
            check(notchHost.expanded, [NSString stringWithFormat:@"returning during close grace cancels dismissal (last=%@ actual=%@ frame=%@)",
                NSStringFromPoint(notchHost.lastPointer), NSStringFromPoint(NSEvent.mouseLocation), NSStringFromRect(notchHost.panel.frame)]);
            NSPoint p = inside(); move(NSMakePoint(p.x+400,p.y-100));
            break;
        }
        case 8:
            check(!notchHost.expanded && !notchHost.progressTimer && notchHost.panel.ignoresMouseEvents, @"pointer exit collapses and restores click-through");
            fixture[@"settings"][@"notchEnabled"] = @NO; publish();
            break;
        case 9:
            check(!notchHost.panel.visible && !notchHost.overlaySpace && !notchHost.globalMonitor
                && !notchHost.localMonitor && !notchHost.compactTimer, @"disabled setting removes panel, overlay Space and observation");
            move(NSMakePoint(NSMidX(notchHost.screen.frame), NSMinY(notchHost.screen.frame)+80));
            fixture[@"settings"][@"notchEnabled"] = @YES; publish();
            break;
        case 10: {
            check(notchHost.panel.visible && !notchHost.expanded,
                [NSString stringWithFormat:@"reenabling restores collapsed notch (visible=%d, expanded=%d)", notchHost.panel.visible, notchHost.expanded]);
            checkOverlayMembership(@"reenabling belongs only to the overlay Space");
            [notchHost suspend:nil];
            check(!notchHost.panel.visible && !notchHost.overlaySpace && !notchHost.compactTimer
                && !notchHost.globalMonitor, @"sleep/session suspension releases overlay Space and observation");
            [notchHost wake:nil];
            check(notchHost.panel.visible && !notchHost.expanded, @"wake restores geometry without expanding");
            checkOverlayMembership(@"wake belongs only to the overlay Space");
            notchHost.reducedMotion = YES;
            move(inside()); [notchHost setExpanded:YES animated:YES];
            check(![notchHost.shape animationForKey:@"morph"] && ![notchHost.bars[0] animationForKey:@"playing"], @"Reduce Motion disables morph and decorative animation");
            fixture[@"status"][@"player"][@"canSeek"] = @NO;
            fixture[@"status"][@"player"][@"canNext"] = @NO;
            [notchHost applySnapshot:fixture];
            check(!notchHost.seek.enabled && !notchHost.next.enabled, @"unsupported controls disabled");
            DeskodyNotchPanel *panel = notchHost.panel;
            uint64_t space = notchHost.overlaySpace;
            NSTimer *progress = notchHost.progressTimer;
            NSRect frame = panel.frame;
            [notchHost spaceChanged:nil];
            [notchHost screenChanged:[NSNotification notificationWithName:NSApplicationDidChangeScreenParametersNotification object:NSApp]];
            check(notchHost.panel == panel && [notchHost panelIsOnScreen] && notchHost.overlaySpace == space && NSEqualRects(panel.frame, frame)
                && notchHost.expanded && progress && notchHost.progressTimer == progress,
                @"Space changes and unchanged display geometry preserve the same open panel and timeline");
            [notchHost stopInteraction];
            check(notchHost.expanded && panel.ignoresMouseEvents && !notchHost.progressTimer && !notchHost.compactTimer,
                @"pausing interaction during a Space change leaves the panel shape open");
            [notchHost spaceChanged:nil];
            check(notchHost.panel == panel && notchHost.expanded && notchHost.progressTimer && !panel.ignoresMouseEvents,
                @"returning to an eligible Space restores open controls in place");
            [notchHost setExpanded:NO animated:NO];
            break;
        }
        case 11: {
            fixture[@"settings"][@"notchNowPlaying"] = @NO;
            [notchHost applySnapshot:fixture];
            check(notchHost.compact.hidden && !notchHost.compactTimer && !notchHost.visualizing,
                @"hiding collapsed now-playing removes artwork, animation and polling");
            check(fabs(notchHost.closedRect.size.width-notchHost.notchSize.width)<.01 && notchHost.globalMonitor,
                @"plain notch uses physical width and keeps hover monitoring");
            checkCollapsedEdge();
            capture(@"/tmp/deskody-notch-plain.png");
            move(NSMakePoint(NSMidX(notchHost.screen.frame),NSMaxY(notchHost.screen.frame)));
            break;
        }
        case 12: {
            check(notchHost.expanded && notchHost.play.enabled, @"hover controls still work with collapsed indicator disabled");
            move(inside());
            [notchHost setExpanded:NO animated:YES];
            [notchHost spaceChanged:nil];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,80*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                check([notchHost.shape animationForKey:@"morph"] != nil, @"Space changes leave an in-progress hover animation intact");
                CGPathRef presentation = ((CAShapeLayer *)notchHost.shape.presentationLayer).path;
                check(presentation != NULL, @"closing has intermediate presentation geometry");
                CGRect before = CGPathGetBoundingBox(presentation);
                [notchHost setExpanded:YES animated:YES];
                CAKeyframeAnimation *reverse = (CAKeyframeAnimation *)[notchHost.shape animationForKey:@"morph"];
                CGRect after = CGPathGetBoundingBox((__bridge CGPathRef)reverse.values.firstObject);
                check(fabs(before.size.height-after.size.height)<.1 && fabs(before.size.width-after.size.width)<.1,
                    @"rapid hover reversal continues from current geometry without a jump");
            });
            break;
        }
        case 13:
            fixture[@"settings"][@"notchNowPlaying"] = @YES;
            [notchHost applySnapshot:fixture];
            check(notchHost.expanded && notchHost.compactTimer && !notchHost.compact.hidden,
                @"restoring collapsed indicator preserves open controls and renews compact observation");
            [notchHost setExpanded:NO animated:NO];
            break;
        case 14: {
            move(NSMakePoint(NSMidX(notchHost.screen.frame), NSMaxY(notchHost.screen.frame)));
            [notchHost setExpanded:YES animated:NO];
            [notchHost collapsePressed:nil];
            [notchHost spaceChanged:nil];
            [notchHost updatePointer:NSEvent.mouseLocation];
            check(!notchHost.hoverTimer && !notchHost.expanded, @"explicit collapse stays closed across a Space change while the pointer remains over it");
            id cover = notchHost.miniCover.artwork.sublayers.lastObject.contents;
            NSColor *tint = barTint();
            fixture[@"status"][@"player"][@"trackId"] = @"track-b";
            [fixture[@"status"][@"player"] removeObjectForKey:@"artwork"];
            [notchHost applySnapshot:fixture];
            NSTimer *deadline = notchHost.artworkTimer;
            fixture[@"status"][@"player"][@"trackId"] = @"track-c";
            [notchHost applySnapshot:fixture];
            check(deadline && notchHost.artworkTimer == deadline && notchHost.miniCover.artwork.sublayers.lastObject.contents == cover
                && notchHost.miniCover.artwork.opacity == 1 && [barTint() isEqual:tint],
                @"missing artwork during rapid skips holds the old cover and tint without restarting the deadline");
            break;
        }
        case 15: {
            id oldTint = (__bridge id)notchHost.bars.firstObject.backgroundColor;
            check(notchHost.artworkTimer && notchHost.miniCover.artwork.opacity == 1,
                @"slow artwork delivery leaves the old cover visible");
            fixture[@"status"][@"player"][@"artwork"] = tealCoverFixture();
            [notchHost applySnapshot:fixture];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120*NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                CABasicAnimation *tint = (CABasicAnimation *)[notchHost.bars.firstObject animationForKey:@"artworkTint"];
                CAAnimation *cover = [notchHost.miniCover.artwork.sublayers.lastObject animationForKey:@"artworkImage"];
                check(!notchHost.artworkTimer && notchHost.miniCover.artwork.sublayers.count == 2
                    && cover && tint && cover.duration == tint.duration,
                    [NSString stringWithFormat:@"the new cover and its tint animate together (waiting=%d layers=%lu cover=%d tint=%d)",
                        notchHost.artworkTimer != nil, (unsigned long)notchHost.miniCover.artwork.sublayers.count, cover != nil, tint != nil]);
                NSColorSpace *space = NSColorSpace.sRGBColorSpace;
                NSColor *previous = [[NSColor colorWithCGColor:(__bridge CGColorRef)oldTint] colorUsingColorSpace:space];
                NSColor *from = [[NSColor colorWithCGColor:(__bridge CGColorRef)tint.fromValue] colorUsingColorSpace:space];
                check(from && fabs(from.redComponent - previous.redComponent) < .02
                    && fabs(from.greenComponent - previous.greenComponent) < .02
                    && fabs(from.blueComponent - previous.blueComponent) < .02,
                    @"the tint fade begins at the outgoing cover color");
            });
            break;
        }
        case 16: {
            NSColor *tint = barTint();
            check(notchHost.miniCover.artwork.sublayers.count == 1
                && tint.blueComponent > tint.redComponent + .2 && tint.greenComponent > .7,
                @"a new dark cover yields a bright tint with its own hue");
            [fixture[@"status"][@"player"] removeObjectForKey:@"artwork"];
            [notchHost applySnapshot:fixture];
            check(notchHost.artworkTimer && notchHost.miniCover.artwork.opacity == 1, @"the next loading gap keeps the new cover");
            [notchHost.artworkTimer fire];
            NSColor *neutral = barTint();
            check(!notchHost.artworkTimer && notchHost.miniCover.artwork.opacity == 0
                && [notchHost.miniCover.artwork animationForKey:@"artworkOpacity"]
                && fabs(neutral.redComponent - neutral.blueComponent) < .01,
                @"the artwork deadline fades to the note and neutral bars");
            fixture[@"status"][@"player"][@"artwork"] = tealCoverFixture();
            [notchHost applySnapshot:fixture];
            break;
        }
        case 17: {
            move(inside());
            [notchHost setExpanded:YES animated:NO];
            CALayer *cover = notchHost.cover.artwork;
            id previous = cover.sublayers.lastObject.contents;
            fixture[@"status"][@"player"][@"trackId"] = @"track-d";
            [fixture[@"status"][@"player"] removeObjectForKey:@"artwork"];
            [notchHost applySnapshot:fixture];
            check(notchHost.expanded && notchHost.artworkTimer && previous
                && cover.opacity == 1 && cover.sublayers.lastObject.contents == previous,
                @"the expanded cover stays visible while the new track's art loads");
            break;
        }
        case 18: {
            CALayer *cover = notchHost.cover.artwork;
            check(notchHost.artworkTimer && cover.opacity == 1, @"the expanded panel retains its cover through delayed art");
            fixture[@"status"][@"player"][@"artwork"] = coverFixture();
            [notchHost applySnapshot:fixture];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120*NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                check(!notchHost.artworkTimer && notchHost.expanded && cover.sublayers.count == 2
                    && [cover.sublayers.lastObject animationForKey:@"artworkImage"],
                    @"the expanded cover crossfades over the previous art");
                check(notchHost.miniCover.artwork.sublayers.count == 1
                    && ![notchHost.miniCover.artwork.sublayers.lastObject animationForKey:@"artworkImage"],
                    @"the hidden compact cover is ready for the next collapse");
            });
            break;
        }
        case 19: {
            NSView *hit = [notchHost.root hitTest:[notchHost.search convertPoint:NSMakePoint(15,10) toView:notchHost.root.superview]];
            check(!notchHost.search.hidden && (hit == notchHost.search || [hit isDescendantOf:notchHost.search]),
                @"the search button sits beside the camera area");
            check(NSMinX(notchHost.search.frame) > NSMidX(notchHost.root.bounds) + notchHost.notchSize.width/2
                && NSMaxX(notchHost.search.frame) <= NSMinX(notchHost.collapse.frame), @"the search button overlaps neither the camera nor collapse");
            check(!notchHost.panel.canBecomeKeyWindow && !notchHost.panel.keyWindow, @"media controls never accept the keyboard");
            CGFloat player = notchHost.openedRect.size.height;
            [notchHost.search performClick:nil];
            check(notchHost.searching && notchHost.panel.keyWindow && notchHost.searchView.field.currentEditor == notchHost.panel.firstResponder,
                @"opening search focuses its field in the nonactivating panel");
            check(notchHost.openedRect.size.height < player / 2 + notchHost.notchSize.height, @"an empty search is smaller than the player");
            check(!notchHost.play.enabled && !notchHost.seek.enabled && !notchHost.next.enabled, @"covered media controls are disabled");
            NSEvent *quit = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:NSEventModifierFlagCommand
                timestamp:0 windowNumber:notchHost.panel.windowNumber context:nil characters:@"q" charactersIgnoringModifiers:@"q" isARepeat:NO keyCode:12];
            check([notchHost.panel performKeyEquivalent:quit], @"Command-Q for the app in front never reaches Deskody");
            [notchHost.searchView.field.currentEditor insertText:@"n"];
            check(!notchHost.searchView.message.length && !searches, @"a single character does not search");
            [notchHost.searchView.field.currentEditor insertText:@"ight"];
            NSPoint p = inside(); move(NSMakePoint(p.x+400,p.y-100));
            break;
        }
        case 20: {
            DeskodyNotchSearch *view = notchHost.searchView;
            check(searches == 1 && [lastSearch[@"query"] isEqual:@"night"] && [lastSearch[@"kind"] isEqual:@"all"],
                @"typing sends one delayed request with the whole query");
            check(notchHost.expanded && notchHost.searching, @"a pointer outside the panel does not interrupt typing");
            check(view.rows.count == 8 && view.selected == 0 && [((DeskodyNotchResult *)view.rows[0]).cover.image isEqual:((DeskodyNotchResult *)view.rows[1]).cover.image],
                @"results show covers that arrived before them");
            check(NSMaxY(notchHost.openedRect) + notchHost.shape.shadowRadius <= notchHost.root.bounds.size.height,
                @"a full result list fits the fixed canvas");
            check([view.rows[0].accessibilityLabel isEqual:@"Night Drive 1, Video · Chromatic City"]
                && [view.rows[2].accessibilityLabel containsString:@"Album · "], @"a mixed list names the kind of each result");
            for (NSUInteger i = 0; i < view.kinds.count; i++) check(!view.kinds[i].hidden && NSMaxX(view.kinds[i].frame) <= NSMaxX(view.bounds) - 20
                && (!i || NSMinX(view.kinds[i].frame) >= NSMaxX(view.kinds[i-1].frame)), @"every kind fits below the field");
            typeCommand(@selector(moveUp:));
            check(view.selected == 7 && NSMinY(view.rows[7].visibleRect) == 0 && view.rows[7].visibleRect.size.height == 36,
                @"arrow keys wrap around and scroll to the selected result");
            typeCommand(@selector(moveDown:));
            check(view.selected == 0, @"arrow keys return to the first result");
            capture(@"/tmp/deskody-notch-search.png");
            move(inside());
            answerSearch(@{@"request":@1, @"kind":@"playlist"});
            typeCommand(@selector(insertBacktab:));
            check(searches == 2 && [lastSearch[@"kind"] isEqual:@"playlist"] && [lastSearch[@"query"] isEqual:@"night"],
                @"Shift-Tab repeats the query for the last kind at once");
            break;
        }
        case 21: {
            DeskodyNotchSearch *view = notchHost.searchView;
            check(view.rows.count == 3 && [view.rows[0].accessibilityLabel isEqual:@"Night playlist 1, Deskody"], @"playlists replace the mixed list and need no kind");
            capture(@"/tmp/deskody-notch-playlists.png");
            answerSearch(@{@"request":@1, @"kind":@"track"});
            NSView *hit = [notchHost.root hitTest:[view.rows[1] convertPoint:NSMakePoint(80,20) toView:notchHost.root.superview]];
            check(hit == view.rows[1], @"results receive real AppKit hit testing");
            failNext = YES;
            [view.rows[1] performClick:nil];
            check([lastTarget isEqual:@"https://music.youtube.com/playlist?list=1"], @"choosing a result plays its own target");
            break;
        }
        case 22: {
            DeskodyNotchSearch *view = notchHost.searchView;
            check(view.rows.count == 3, @"late results of an earlier request are ignored");
            check(notchHost.searching && !view.busy && [view.message containsString:@"save failed"], @"a failed start keeps the results and shows why");
            CGFloat oneLine = view.desiredHeight;
            [view showError:[@"" stringByPaddingToLength:240 withString:@"A long provider error " startingAtIndex:0]];
            check(view.desiredHeight > oneLine && NSMaxY(notchHost.openedRect) + notchHost.shape.shadowRadius <= notchHost.root.bounds.size.height,
                @"a long error wraps within the fixed canvas");
            capture(@"/tmp/deskody-notch-search-error.png");
            lastTarget = nil;
            typeCommand(@selector(insertNewline:));
            check([lastTarget isEqual:@"https://music.youtube.com/playlist?list=1"], @"Return plays the selected result");
            break;
        }
        case 23: {
            check(!notchHost.searching && notchHost.expanded && notchHost.flow.enabled && notchHost.searchView.hidden,
                @"a started result returns to the player");
            check(!notchHost.panel.keyWindow && !notchHost.panel.canBecomeKeyWindow && !NSApp.active, @"closing search hands the keyboard back");
            [notchHost.search performClick:nil];
            check(!notchHost.searchView.field.stringValue.length && !notchHost.searchView.rows.count
                && notchHost.searchView.kinds[0].hidden, @"search reopens empty, without the kinds");
            [notchHost.searchView.field.currentEditor insertText:@"x"];
            typeCommand(@selector(cancelOperation:));
            check(notchHost.searching && !notchHost.searchView.field.stringValue.length, @"Escape clears the query first");
            typeCommand(@selector(cancelOperation:));
            check(!notchHost.searching && notchHost.expanded, @"Escape on an empty field returns to the player");
            [notchHost beginSearch];
            [notchHost setExpanded:NO animated:YES];
            check(!notchHost.searching && !notchHost.panel.keyWindow, @"collapsing releases the keyboard");
            [notchHost setExpanded:YES animated:NO];
            [notchHost beginSearch];
            [notchHost.searchView resetForSource:@"Spotify"];
            [notchHost.searchView.field.currentEditor insertText:@"night"];
            check(notchHost.searchView.kinds[2].hidden && !notchHost.searchView.kinds[3].hidden, @"Spotify offers no videos");
            fixture[@"searchSource"] = NSNull.null;
            [notchHost applySnapshot:fixture];
            check(!notchHost.searching && notchHost.search.hidden && searches == 2, @"a player without a catalogue offers no search");
            break;
        }
        case 24: {
            check(notchHost.like.hidden && notchHost.keep.hidden, @"a player that cannot like or restart music shows neither button");
            fixture[@"searchSource"] = @"YouTube Music";
            fixture[@"status"][@"player"][@"liked"] = @NO;
            fixture[@"status"][@"player"][@"canQueue"] = @YES;
            fixture[@"status"][@"manualOverride"] = @YES;
            fixture[@"status"][@"keep"] = [@{@"kept":@NO, @"music":@{@"kind":@"playlist", @"title":@"Deep Focus", @"artist":@"Deskody", @"url":@"x"}} mutableCopy];
            fixture[@"library"] = [@{@"favorites":@[], @"recents":@[earlier(@"playlist", @"Deep Focus", @"Deskody", 1),
                earlier(@"video", @"Night Drive", @"Chromatic City", 2), earlier(@"track", @"Rainy Window", @"Low Tide", 3)]} mutableCopy];
            fixture[@"settings"][@"enabled"] = @NO;
            [notchHost applySnapshot:fixture];
            check(notchHost.keep.hidden && !notchHost.like.hidden, @"the pin is hidden while flow control is off");
            fixture[@"settings"][@"enabled"] = @YES;
            [notchHost applySnapshot:fixture];
            move(inside());
            check(reaches(notchHost.like) && reaches(notchHost.keep) && reaches(notchHost.resume), @"like, keep and resume receive clicks");
            check(NSMaxX(notchHost.contextLabel.frame) <= NSMinX(notchHost.resume.frame) && NSMaxX(notchHost.resume.frame) <= NSMinX(notchHost.keep.frame)
                && !notchHost.contextLabel.hidden, @"the pin and resume end the row that names the rule");
            check(notchHost.repeat.hidden && notchHost.shuffle.hidden, @"a player that reports neither repeat nor shuffle shows neither button");
            check(NSMaxX(notchHost.like.frame) <= NSMinX(notchHost.previous.frame), @"the new buttons overlap no other control");
            check([notchHost.keep.toolTip isEqual:@"Always play this in this app: Deep Focus"], @"keep names the music it would use");
            capture(@"/tmp/deskody-notch-actions.png");
            [notchHost.like performClick:nil];
            break;
        }
        case 25: {
            check([notchHost.like.toolTip isEqual:@"Remove like"] && !notchHost.localError, @"a like is shown once the player confirms it");
            [notchHost.keep performClick:nil];
            break;
        }
        case 26: {
            [notchHost.undo mouseEntered:notchHost.panel.currentEvent];
            NSRect undoTitle = [notchHost.undo.cell titleRectForBounds:notchHost.undo.bounds];
            check(NSMinX(undoTitle) >= 0 && NSMaxX(undoTitle) <= NSWidth(notchHost.undo.bounds)
                && fabs(NSMidX(undoTitle) - NSMidX(notchHost.undo.bounds)) <= 1.5
                && NSMinX(notchHost.undo.frame) >= NSMaxX(notchHost.errorLabel.frame), @"undo keeps its text centred inside its button");
            check(!notchHost.keep.enabled && !notchHost.undo.hidden && reaches(notchHost.undo)
                && [notchHost.errorLabel.stringValue containsString:@"Visual Studio Code"], @"a kept rule says what it does and offers to undo it");
            check(notchHost.openedRect.size.height == notchHost.notchSize.height + 210, @"the notice uses the error row");
            capture(@"/tmp/deskody-notch-kept.png");
            [notchHost.undo performClick:nil];
            break;
        }
        case 27: {
            check(notchHost.keep.enabled && notchHost.undo.hidden && !notchHost.errorLabel.stringValue.length
                && notchHost.openedRect.size.height == notchHost.notchSize.height + 172, @"undo returns the compact player");
            [notchHost.search performClick:nil];
            DeskodyNotchSearch *view = notchHost.searchView;
            check(view.rows.count == 3 && !view.lists[0].hidden && view.lists[1].hidden && !view.clear.hidden && view.kinds[0].hidden,
                @"an empty search lists the music picked before");
            DeskodyNotchResult *row = (DeskodyNotchResult *)view.rows[0];
            DeskodyNotchResult *second = (DeskodyNotchResult *)view.rows[1];
            check(reaches(row.star) && reaches(row.queue) && second.star.hidden, @"only the current row offers to become a favourite");
            check(reaches(second.queue) && NSMaxX(second.labels[0].frame) <= NSMinX(second.queue.frame), @"every row can be added to the queue");
            check(NSMaxX(row.labels[0].frame) <= NSMinX(row.star.frame) && NSMaxX(row.star.frame) <= NSMinX(row.queue.frame)
                && NSMaxX(row.queue.frame) <= NSMaxX(row.bounds), @"row actions overlap neither text nor each other");
            check(row.playShade.hidden, @"a selected row shows no play symbol without the pointer");
            [row mouseMoved:[NSEvent new]];
            check(!row.playShade.hidden && NSEqualRects(row.playShade.frame, row.cover.frame) && reaches(row), @"the pointer brings the play symbol over the cover");
            [row.star performClick:nil];
            break;
        }
        case 28: {
            DeskodyNotchSearch *view = notchHost.searchView;
            check(((DeskodyNotchResult *)view.rows[0]).favorite && !view.lists[1].hidden && view.rows.count == 3, @"a favourite keeps its place and opens its list");
            typeCommand(@selector(moveDown:));
            lastTarget = nil;
            // A real key event, so that the text system's own bindings are covered.
            __block id monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
                [NSEvent removeMonitor:monitor];
                monitor = nil;
                [(NSTextView *)notchHost.searchView.field.currentEditor interpretKeyEvents:@[event]];
                return nil;
            }];
            [NSApp postEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:NSEventModifierFlagShift
                timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:notchHost.panel.windowNumber context:nil
                characters:@"\r" charactersIgnoringModifiers:@"\r" isARepeat:NO keyCode:36] atStart:NO];
            break;
        }
        case 29: {
            DeskodyNotchSearch *view = notchHost.searchView;
            check([lastTarget hasSuffix:@"earlier2"], @"Shift-Return adds the selected music to the queue");
            check(notchHost.searching && !notchHost.busy && ((DeskodyNotchResult *)view.rows[1]).queued && !view.message.length,
                @"queueing keeps the search open and marks the row");
            capture(@"/tmp/deskody-notch-recents.png");
            typeCommand(@selector(insertTab:));
            check(view.rows.count == 1 && view.clear.hidden, @"Tab switches to favourites");
            typeCommand(@selector(insertTab:));
            [view.clear performClick:nil];
            break;
        }
        case 30: {
            DeskodyNotchSearch *view = notchHost.searchView;
            check(view.lists[0].hidden && !view.lists[1].hidden && view.rows.count == 1, @"favourites take over once recent music is cleared");
            [notchHost endSearch];
            NSMutableDictionary *player = fixture[@"status"][@"player"];
            check(notchHost.save.hidden, @"a player that cannot save shows no save button");
            player[@"canSave"] = @YES;
            player[@"canSeek"] = @YES;
            player[@"playing"] = @NO;
            player[@"duration"] = @212;
            player[@"position"] = @60;
            player[@"repeat"] = @"off";
            player[@"shuffle"] = @NO;
            player[@"canRepeatOne"] = @YES;
            [player removeObjectForKey:@"displayDuration"];
            player[@"sampledAt"] = @(NSDate.date.timeIntervalSince1970);
            [notchHost applySnapshot:fixture];
            NSArray<NSButton *> *row = @[notchHost.like, notchHost.save, notchHost.previous, notchHost.back, notchHost.play,
                notchHost.forward, notchHost.next, notchHost.repeat, notchHost.shuffle];
            for (NSUInteger i = 0; i < row.count; i++) check(reaches(row[i])
                && (!i || NSMaxX(row[i - 1].frame) <= NSMinX(row[i].frame)), @"each control receives clicks and overlaps no other");
            capture(@"/tmp/deskody-notch-actions.png");
            NSArray *ready = [[row arrayByAddingObjectsFromArray:@[notchHost.flow, notchHost.keep]] valueForKey:@"enabled"];
            BOOL seekable = notchHost.seek.enabled;
            // Not performClick:, which runs the main queue and so may deliver the answer first.
            [notchHost forwardPressed:nil];
            check(notchHost.busy && seekable && notchHost.seek.enabled
                && [ready isEqual:[[row arrayByAddingObjectsFromArray:@[notchHost.flow, notchHost.keep]] valueForKey:@"enabled"]],
                @"a command on its way dims no control");
            // Everything but a further step waits for the answer.
            [notchHost likePressed:nil];
            [notchHost savePressed:nil];
            [notchHost keepPressed:nil];
            check(!notchHost.searching && [lastTransport[@"action"][@"kind"] isEqual:@"seek"], @"a second command is ignored until the first one ends");
            [notchHost.forward performClick:nil];
            [notchHost.forward performClick:nil];
            check([notchHost.elapsed.stringValue isEqual:@"1:30"], @"every step shows at once");
            break;
        }
        case 31: {
            check(fabs([lastTransport[@"action"][@"position"] doubleValue] - 90) < .5 && !notchHost.busy
                && [lastTransport[@"action"][@"trackId"] isEqual:fixture[@"status"][@"player"][@"trackId"]], @"collected steps end in one more seek");
            fixture[@"status"][@"player"][@"position"] = @4;
            fixture[@"status"][@"player"][@"sampledAt"] = @(NSDate.date.timeIntervalSince1970);
            notchHost.pendingSeek = nil;
            [notchHost applySnapshot:fixture];
            [notchHost.back performClick:nil];
            break;
        }
        case 32: {
            check([lastTransport[@"action"][@"position"] doubleValue] == 0, @"going back stops at the start");
            // Not performClick:, which runs the main queue and so delivers the answer first.
            [notchHost savePressed:nil];
            check(notchHost.searching && !notchHost.searchView.rows.count && notchHost.searchView.desiredHeight < 60, @"the playlist choice opens as a single field");
            break;
        }
        case 33: {
            DeskodyNotchSearch *view = notchHost.searchView;
            DeskodyNotchResult *done = (DeskodyNotchResult *)view.rows[0];
            check(view.rows.count == 3 && !view.message.length && view.lists[0].hidden && view.kinds[0].hidden, @"playlists replace the search lists, and late answers are dropped");
            check(done.saved && !done.mark.hidden && view.selected == 1 && done.star.hidden && done.queue.hidden, @"a playlist that has the song is marked and not suggested");
            capture(@"/tmp/deskody-notch-save.png");
            [done performClick:nil];
            check(!lastSave && view.message.length, @"a song is not added twice");
            [notchHost.searchView.field.currentEditor insertText:@"calis"];
            check(view.rows.count == 1 && searches == 2, @"typing filters the playlists without searching");
            // The next song starts while the user is choosing.
            fixture[@"status"][@"player"][@"trackId"] = @"next-song";
            [notchHost applySnapshot:fixture];
            typeCommand(@selector(insertNewline:));
            break;
        }
        case 34: {
            check([lastSave[@"playlist"] isEqual:@"PLstudy"] && ![lastSave[@"trackId"] isEqual:@"next-song"] && [lastSave count] == 3,
                @"Return saves the song the user chose, also after the next one starts");
            check(!notchHost.searching && notchHost.undo.hidden && [notchHost.errorLabel.stringValue isEqual:@"Saved to “Ders Çalış”"],
                @"the player returns and says where the song went");
            capture(@"/tmp/deskody-notch-saved.png");
            check(notchHost.browse.hidden, @"a player without a library shows no library button");
            fixture[@"hasCollection"] = @YES;
            [notchHost applySnapshot:fixture];
            check(reaches(notchHost.browse) && NSMinX(notchHost.browse.frame) >= NSMaxX(notchHost.flow.frame)
                && NSMaxX(notchHost.browse.frame) <= NSMidX(notchHost.root.bounds) - notchHost.notchSize.width/2,
                @"the library button sits between flow control and the camera");
            // From the search straight into the library.
            [notchHost beginSearch];
            [notchHost browsePressed:nil];
            check(notchHost.searching && notchHost.searchView.browsing && notchHost.panel.keyWindow && !notchHost.searchView.rows.count,
                @"the library opens with the keyboard in its field");
            break;
        }
        case 35: {
            DeskodyNotchSearch *view = notchHost.searchView;
            check(view.rows.count == 7 && !view.message.length && view.lists[0].hidden, @"the library replaces the search lists, and late answers are dropped");
            check([view.rows[0].accessibilityLabel isEqual:@"Liked music, Playlist · Auto playlist"]
                && [view.rows[2].accessibilityLabel isEqual:@"Quiet Harbor, Album · Example Trio · 2019"], @"the mixed library names kind, owner and size");
            check(!view.kinds[0].hidden && view.kinds[1].hidden && view.kinds[2].hidden && !view.kinds[3].hidden && !view.kinds[4].hidden,
                @"the library offers only the kinds it holds");
            check(NSMaxY(notchHost.openedRect) + notchHost.shape.shadowRadius <= notchHost.root.bounds.size.height, @"the library fits the fixed canvas");
            check([notchHost.search.toolTip isEqual:@"Search music"] && [notchHost.browse.toolTip isEqual:@"Close library"], @"the library closes with the button that opened it");
            [notchHost searchPressed:nil];
            check(notchHost.searching && !view.browsing && [notchHost.search.toolTip isEqual:@"Close search"], @"the other header button moves from the library to the search");
            [notchHost flowPressed:nil];
            check(notchHost.showingRules && !notchHost.searching && !notchHost.panel.keyWindow, @"flow control replaces an open search and releases the keyboard");
            [notchHost browsePressed:nil];
            check(!notchHost.showingRules && view.browsing && notchHost.panel.keyWindow && view.rows.count == 7, @"the library replaces the rules");
            capture(@"/tmp/deskody-notch-library.png");
            typeCommand(@selector(insertTab:));
            check(view.rows.count == 2 && [view.rows[0].accessibilityLabel isEqual:@"Quiet Harbor, Example Trio · 2019"], @"Tab narrows the library to albums");
            typeCommand(@selector(insertBacktab:));
            [view.field.currentEditor insertText:@"calis"];
            check(view.rows.count == 1 && searches == 2, @"typing filters the library without searching");
            [notchHost browsePressed:nil];
            check(!notchHost.searching && notchHost.expanded, @"the library button returns to the player");
            [notchHost browsePressed:nil];
            check(view.rows.count == 7 && !view.field.stringValue.length, @"the library shown before is there at once");
            typeCommand(@selector(moveDown:));
            lastTarget = nil;
            typeCommand(@selector(insertNewline:));
            break;
        }
        case 36: {
            check([lastTarget isEqual:@"https://music.youtube.com/playlist?list=PLstudy"] && !notchHost.searching && notchHost.expanded,
                @"Return plays the chosen playlist and returns to the player");
            [fixture removeObjectForKey:@"hasCollection"];
            [fixture removeObjectForKey:@"library"];
            fixture[@"searchSource"] = NSNull.null;
            [notchHost applySnapshot:fixture];
            [notchHost.shuffle performClick:nil];
            break;
        }
        case 37: {
            check([notchHost.shuffle.toolTip isEqual:@"Turn off shuffle"] && [notchHost.shuffle.contentTintColor isEqual:NSColor.whiteColor]
                && ![notchHost.repeat.contentTintColor isEqual:NSColor.whiteColor], @"shuffle lights up once the player confirms it");
            [notchHost.repeat performClick:nil];
            break;
        }
        case 38: {
            check([lastTransport[@"action"][@"mode"] isEqual:@"all"] && [notchHost.repeat.toolTip isEqual:@"Repeat this song"], @"repeat starts with the whole list");
            [notchHost repeatPressed:nil];
            // The timeline is released while the player still answers.
            notchHost.seek.doubleValue = 120;
            [notchHost seekChanged:notchHost.seek];
            check(notchHost.busy && [notchHost.elapsed.stringValue isEqual:@"2:00"], @"the timeline stays where it was released");
            break;
        }
        case 39: {
            check([lastTransport[@"action"][@"position"] doubleValue] == 120, @"a seek released during another command follows it");
            check([fixture[@"status"][@"player"][@"repeat"] isEqual:@"one"] && [notchHost.repeat.toolTip isEqual:@"Turn off repeat"], @"repeat continues with the song");
            capture(@"/tmp/deskody-notch-modes.png");
            // A player that does not report repeating one song goes straight back to off.
            fixture[@"status"][@"player"][@"repeat"] = @"all";
            fixture[@"status"][@"player"][@"canRepeatOne"] = @NO;
            [notchHost applySnapshot:fixture];
            check([notchHost.repeat.toolTip isEqual:@"Turn off repeat"], @"repeat offers only what the player reports");
            [notchHost.repeat performClick:nil];
            check([lastTransport[@"action"][@"mode"] isEqual:@"off"], @"repeat ends with off");
            break;
        }
        case 40: {
            NSMutableArray *rules = [NSMutableArray new];
            for (NSArray *rule in @[@[@"Study", @[@"Preview", @"Visual Studio Code"]], @[@"Writing", @[@"Microsoft Word"]], @[@"Code", @[@"Visual Studio Code"]],
                @[@"Browsing", @[@"Google Chrome"]], @[@"Design", @[@"Figma"]], @[@"Mail", @[@"Mail"]]])
                [rules addObject:ruleFixture(rule[0], rule[1], NO, 60 - (NSInteger)rules.count)];
            [rules addObject:ruleFixture(@"Watching", @[@"QuickTime Player"], YES, 1)];
            rules[0][@"enabled"] = @YES;
            fixture[@"settings"][@"rules"] = rules;
            fixture[@"status"][@"activeRule"] = @"Study";
            fixture[@"status"][@"context"] = @{@"app":@"Visual Studio Code"};
            [notchHost applySnapshot:fixture];
            move(inside());
            check([notchHost.contextLabel.stringValue isEqual:@"Study"] && [notchHost.flow.toolTip isEqual:@"Flow control · Study"], @"the player names the rule in effect");
            capture(@"/tmp/deskody-notch-rules-entry.png");
            check(reaches(notchHost.flow) && NSMaxX(notchHost.flow.frame) < NSMidX(notchHost.root.bounds) - notchHost.notchSize.width/2, @"flow control sits beside the camera area");
            [notchHost.flow performClick:nil];
            check(notchHost.showingRules && !notchHost.panel.canBecomeKeyWindow && !notchHost.panel.keyWindow, @"the rules open without taking the keyboard");
            check(!notchHost.play.enabled && !notchHost.like.enabled, @"the covered player is disabled");
            check([notchHost.shape animationForKey:@"morph"] && [notchHost.rulesView.layer animationForKey:@"reveal"], @"the notch grows into the rules");
            break;
        }
        case 41: {
            DeskodyNotchRules *view = notchHost.rulesView;
            check(notchHost.expanded && !view.hidden && notchHost.body.layer.opacity == 0, @"the rules replace the player");
            check([[view.rows valueForKey:@"rule"] isEqual:@[@"Watching", @"Study", @"Writing", @"Code", @"Browsing", @"Design", @"Mail"]],
                @"pause rules come first, then higher priorities, as in the menu");
            check([view.rows[1].accessibilityLabel isEqual:@"Study, Active now · Preview, Visual Studio Code"] && [view.rows[1].accessibilityValue isEqual:@1]
                && [view.rows[2].accessibilityValue isEqual:@0], @"each rule says where it applies, whether it is on and which one is current");
            check(reaches(view.flow) && reaches(view.rows[0]) && NSMaxY(notchHost.openedRect) + notchHost.shape.shadowRadius <= notchHost.root.bounds.size.height,
                @"whole rows receive clicks and the page fits the fixed canvas");
            check(reaches(notchHost.flow) && notchHost.search.hidden && [notchHost.flow.toolTip isEqual:@"Close rules"], @"the page closes with the button that opened it");
            check(reaches(view.open) && [view.open.accessibilityLabel isEqual:@"Open Deskody"], @"the page leads to the main window");
            capture(@"/tmp/deskody-notch-rules.png");
            // Not performClick:, which runs the main queue and so may deliver the answer first.
            [NSApp sendAction:view.rows[2].action to:view.rows[2].target from:view.rows[2]];
            [NSApp sendAction:view.rows[3].action to:view.rows[3].target from:view.rows[3]];
            [NSApp sendAction:view.rows[4].action to:view.rows[4].target from:view.rows[4]];
            [NSApp sendAction:view.rows[4].action to:view.rows[4].target from:view.rows[4]];
            check(notchHost.busy && switched.count == 1 && [view.rows[2].accessibilityValue isEqual:@1] && [view.rows[3].accessibilityValue isEqual:@1]
                && [view.rows[4].accessibilityValue isEqual:@0], @"several switches respond at once while the first is being saved");
            break;
        }
        case 42: {
            DeskodyNotchRules *view = notchHost.rulesView;
            NSArray *rules = fixture[@"settings"][@"rules"];
            check(!notchHost.busy && !notchHost.toggles.count && [rules[1][@"enabled"] isEqual:@YES] && [rules[2][@"enabled"] isEqual:@YES]
                && [rules[3][@"enabled"] isEqual:@NO], @"every switch is saved, one after the other");
            capture(@"/tmp/deskody-notch-rules-on.png");
            failNext = YES;
            [NSApp sendAction:view.rows[0].action to:view.rows[0].target from:view.rows[0]];
            check([view.rows[0].accessibilityValue isEqual:@1], @"a switch moves before it is saved");
            break;
        }
        case 43: {
            DeskodyNotchRules *view = notchHost.rulesView;
            check([view.rows[0].accessibilityValue isEqual:@0] && [view.message containsString:@"save failed"] && notchHost.showingRules, @"a failed change returns the switch and says why");
            check(NSMaxY(notchHost.openedRect) + notchHost.shape.shadowRadius <= notchHost.root.bounds.size.height, @"the error fits the fixed canvas");
            capture(@"/tmp/deskody-notch-rules-error.png");
            [notchHost.flow performClick:nil];
            check(notchHost.openedRect.size.height == notchHost.notchSize.height + 172
                && fabs(CGPathGetBoundingBox((__bridge CGPathRef)((CAKeyframeAnimation *)[notchHost.shape animationForKey:@"morph"]).values.lastObject).size.height
                    - notchHost.openedRect.size.height) < .01, @"closing the page after an error moves straight to the player's height");
            check(!notchHost.showingRules && notchHost.expanded && notchHost.like.enabled && !notchHost.errorLabel.stringValue.length, @"closing the page returns to the player");
            NSArray *rules = fixture[@"settings"][@"rules"];
            fixture[@"settings"][@"rules"] = @[];
            [notchHost applySnapshot:fixture];
            [notchHost.flow performClick:nil];
            check(notchHost.body.layer.opacity == 0 && notchHost.rulesView.layer.opacity == 1
                && [view.message isEqual:@"Create your first rule in Deskody."], @"without rules the page says where to start");
            // Pages of equal height still change places.
            notchHost.openedRect = NSMakeRect(12, 0, notchHost.openedRect.size.width, notchHost.notchSize.height + 172);
            [notchHost flowPressed:nil];
            check(notchHost.body.layer.opacity == 1 && notchHost.rulesView.layer.opacity == 0, @"pages of equal height change places");
            [notchHost flowPressed:nil];
            fixture[@"settings"][@"rules"] = rules;
            [notchHost setExpanded:NO animated:NO];
            [notchHost applySnapshot:fixture];
            [notchHost setExpanded:YES animated:NO];
            check(!notchHost.showingRules && notchHost.body.layer.opacity == 1 && notchHost.rulesView.hidden, @"the notch opens with the player again");
            break;
        }
        case 44: {
            check(notchHost.cover.artwork.sublayers.count == 1, @"the expanded fade releases its outgoing layer");
            [fixture[@"status"][@"player"] removeObjectForKey:@"artwork"];
            [notchHost applySnapshot:fixture];
            [notchHost.artworkTimer fire];
            check(notchHost.cover.artwork.opacity == 0 && [notchHost.cover.artwork animationForKey:@"artworkOpacity"],
                @"the expanded panel fades to the music note when the cover never arrives");
            [notchHost accessibilityChanged:nil];
            [notchHost setExpanded:NO animated:NO];
            fixture[@"settings"][@"notchFullscreen"] = @NO;
            [notchHost applySnapshot:fixture];
            break;
        }
        case 45: {
            check(!notchHost.overlaySpace, @"desktop-only notch uses AppKit Space membership");
            if (self.expected) {
                check(!notchHost.panel.onActiveSpace && !notchHost.globalMonitor && !notchHost.compactTimer && !notchHost.progressTimer,
                    @"disabling fullscreen visibility removes controls and observation immediately");
                fixture[@"settings"][@"notchFullscreen"] = @YES;
                [notchHost applySnapshot:fixture];
            } else if (!notchHost.panel.onActiveSpace) {
                check(!notchHost.globalMonitor && !notchHost.compactTimer, @"disabling fullscreen also hides the notch on the owner's fullscreen Space");
                fixture[@"settings"][@"notchFullscreen"] = @YES;
                [notchHost applySnapshot:fixture];
            } else {
                check(notchHost.panel.visible && notchHost.globalMonitor, @"fullscreen preference leaves desktop notch available");
                move(NSMakePoint(NSMidX(notchHost.screen.frame), NSMinY(notchHost.screen.frame)+80));
                move(NSMakePoint(NSMidX(notchHost.screen.frame), NSMaxY(notchHost.screen.frame)));
                check(notchHost.hoverTimer != nil, @"leaving and returning rearms hover after explicit collapse");
            }
            break;
        }
        case 46: {
            if (self.expected) check([notchHost panelIsOnScreen] && notchHost.globalMonitor && notchHost.compactTimer,
                @"fullscreen opt-in restores controls in place without changing focus");
            DeskodyNotchHost *host = notchHost;
            deskody_notch_destroy();
            check(!host.globalMonitor && !host.localMonitor && !host.compactTimer && !host.progressTimer
                && !host.panel.visible && !host.overlaySpace, @"teardown releases native resources");
            move(self.originalPointer);
            check(mediaCommands == 24 && searches == 2, @"only explicit test controls produced media commands");
            [self.timer invalidate]; [NSApp terminate:nil];
            break;
        }
        default: check(NO,@"test should complete");
    }
}
@end
static NSMutableArray<NSDictionary *> *asked, *edited, *suggested, *picked;
static void drawerAction(const char *name, const char *payload, bool enabled) {
    (void)enabled;
    NSString *kind = [NSString stringWithUTF8String:name];
    if ([kind isEqual:@"queueEdit"]) [edited addObject:object(payload)];
    if ([kind isEqual:@"suggestions"]) [suggested addObject:object(payload)];
    if ([kind isEqual:@"playTarget"]) [picked addObject:object(payload)];
    if ([kind isEqual:@"queue"]) [picked addObject:@{@"queue":[NSString stringWithUTF8String:payload]}];
    if (![@[@"upcoming", @"lyrics"] containsObject:kind]) return;
    NSMutableDictionary *question = [object(payload) mutableCopy];
    question[@"kind"] = kind;
    [asked addObject:question];
}
static void answerDrawer(NSDictionary *payload) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    deskody_notch_drawer([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding].UTF8String);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
}
static BOOL fitsCanvas(void) {
    return NSMaxY(notchHost.openedRect) + notchHost.shape.shadowRadius <= notchHost.root.bounds.size.height
        && NSMaxY([notchHost.drawer convertRect:notchHost.drawer.bounds toView:notchHost.root]) <= NSMaxY(notchHost.openedRect) + .01;
}
static void settle(NSTimeInterval seconds) { [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]]; }
static void finishEdit(const char *error) { deskody_notch_result(error); settle(.1); }
static NSString *order(void) {
    NSMutableString *entries = [NSMutableString new];
    for (DeskodyNotchSong *row in notchHost.drawer.rows) {
        check(row.frame.origin.y == row.index * dnSongHeight && row.index == [notchHost.drawer.rows indexOfObject:row], @"a row is where its number says");
        [entries appendString:row.entry];
    }
    return entries;
}
// `y` is counted from the top of the visible part of the list.
static NSEvent *mouseAt(NSEventType type, CGFloat y) {
    NSClipView *clip = notchHost.drawer.scroll.contentView;
    NSPoint point = [clip convertPoint:NSMakePoint(120, clip.bounds.origin.y + y) toView:nil];
    return [NSEvent mouseEventWithType:type location:point modifierFlags:0 timestamp:0 windowNumber:notchHost.panel.windowNumber
        context:nil eventNumber:0 clickCount:1 pressure:1];
}
static NSDictionary *lastEdit(void) { NSDictionary *last = edited.lastObject; return last[@"edit"]; }
static void testQueue(void) {
    DeskodyNotchDrawer *drawer = notchHost.drawer;
    edited = [NSMutableArray new];
    NSMutableArray *songs = [NSMutableArray new];
    for (NSUInteger i = 0; i < 12; i++) [songs addObject:@{@"kind":@"track", @"title":[NSString stringWithFormat:@"Harbour Lights %lu", (unsigned long)i + 1], @"artist":@"Low Tide",
        @"url":@"https://music.youtube.com/watch?v=same0000000", @"entry":[NSString stringWithFormat:@"%c", (char)('a' + i)]}];
    [notchHost.upcoming performClick:nil];
    void (^answer)(NSArray *) = ^(NSArray *list) { answerDrawer(@{@"request":asked.lastObject[@"request"], @"upcoming":list}); };
    answer(songs);
    DeskodyNotchSong *(^row)(NSUInteger) = ^(NSUInteger i) { return (DeskodyNotchSong *)drawer.rows[i]; };
    check([order() isEqual:@"abcdefghijkl"] && [row(0).accessibilityRole isEqual:NSAccessibilityButtonRole], @"songs with a place in the queue are controls");
    check(row(1).next.hidden && row(1).remove.hidden && row(1).handle.hidden, @"a resting row shows no buttons");
    row(0).pointed = row(1).pointed = YES;
    check(reaches(row(1).next) && reaches(row(1).remove) && !row(1).handle.hidden && !row(1).playShade.hidden, @"the row under the pointer offers its actions");
    check(row(0).next.hidden && reaches(row(0).remove), @"the first song already plays next");
    check(NSMaxX(row(1).labels[0].frame) <= NSMinX(row(1).next.frame) && NSMaxX(row(1).next.frame) <= NSMinX(row(1).remove.frame)
        && NSMaxX(row(1).remove.frame) <= NSMinX(row(1).handle.frame), @"a title ends before the buttons");
    row(0).pointed = NO;
    capture(@"/tmp/deskody-notch-queue-hover.png");
    check([row(1).next.toolTip isEqual:@"Play next"] && row(1).accessibilityCustomActions.count == 4 && row(0).accessibilityCustomActions.count == 2, @"VoiceOver offers what fits the song's place");
    check([row(1) menuForEvent:[NSEvent new]].itemArray.count == 5 && [[row(1) menuForEvent:[NSEvent new]].itemArray[1].title isEqual:@"Play next"], @"the context menu offers the same");

    NSUInteger reads = asked.count;
    [row(3).next performClick:nil];
    check(edited.count == 1 && [edited[0][@"entry"] isEqual:@"d"] && [edited[0][@"playerId"] isEqual:@"browser:music.youtube.com"]
        && [lastEdit() isEqual:@{@"kind":@"move"}], @"play next moves the song right after the current one");
    check([order() isEqual:@"dabcefghijkl"], @"the list follows at once");
    [row(1).remove performClick:nil];
    [row(2) mouseDown:mouseAt(NSEventTypeLeftMouseDown, 90)];
    [row(2) mouseUp:mouseAt(NSEventTypeLeftMouseUp, 90)];
    check(edited.count == 1 && drawer.rows.count == 12, @"one change follows another");
    finishEdit(NULL);
    check(asked.count == reads + 1 && [order() isEqual:@"dabcefghijkl"], @"the queue is read again after a change");
    answer(songs);
    check([order() isEqual:@"abcdefghijkl"], @"the player's answer has the last word");

    [row(1).remove performClick:nil];
    check([lastEdit() isEqual:@{@"kind":@"remove"}] && [order() isEqual:@"acdefghijkl"], @"a removed song leaves at once");
    finishEdit("Test: refused");
    check([order() isEqual:@"abcdefghijkl"] && [notchHost.errorLabel.stringValue isEqual:@"Test: refused"] && fitsCanvas(), @"a refused change comes back with its reason");
    notchHost.localError = nil;
    [notchHost syncMedia];
    answer(songs);

    // From the first row to the middle of the third.
    DeskodyNotchSong *first = row(0);
    [first mouseDown:mouseAt(NSEventTypeLeftMouseDown, 18)];
    [first mouseDragged:mouseAt(NSEventTypeLeftMouseDragged, 20)];
    check(!drawer.holding, @"a shaky click is not a drag");
    [first mouseDragged:mouseAt(NSEventTypeLeftMouseDragged, 92)];
    check(drawer.holding && first.lifted && first.frame.origin.y == 74 && row(1).frame.origin.y == 0 && row(2).frame.origin.y == 36 && row(3).frame.origin.y == 108, @"the others make room for a dragged song");
    capture(@"/tmp/deskody-notch-queue-drag.png");
    // The next song starts and its queue arrives during the drag.
    fixture[@"status"][@"player"][@"trackId"] = @"eeeeeeeeeee";
    [notchHost applySnapshot:fixture];
    answer([songs subarrayWithRange:NSMakeRange(1, 11)]);
    check(drawer.dragged == first && drawer.rows.count == 12, @"a new queue does not end a drag");
    NSUInteger before = edited.count;
    [first mouseUp:mouseAt(NSEventTypeLeftMouseUp, 92)];
    check(edited.count == before + 1 && [edited.lastObject[@"entry"] isEqual:@"a"] && [lastEdit() isEqual:(@{@"kind":@"move", @"after":@"c"})], @"a drop names the song above");
    check([order() isEqual:@"bcadefghijkl"] && !drawer.holding && !first.lifted, @"the song stays where it was dropped");
    finishEdit(NULL);
    answer(songs);

    before = edited.count;
    [row(1) mouseDown:mouseAt(NSEventTypeLeftMouseDown, 54)];
    [drawer.rows[1] mouseDragged:mouseAt(NSEventTypeLeftMouseDragged, 64)];
    [drawer.rows[1] mouseUp:mouseAt(NSEventTypeLeftMouseUp, 64)];
    check(edited.count == before && [order() isEqual:@"abcdefghijkl"], @"a song dropped in its place changes nothing");

    first = row(0);
    [first mouseDown:mouseAt(NSEventTypeLeftMouseDown, 18)];
    [first mouseDragged:mouseAt(NSEventTypeLeftMouseDragged, NSHeight(drawer.scroll.frame) + 30)];
    settle(1.5);
    check(NSMaxY(drawer.scroll.documentVisibleRect) == NSHeight(drawer.scroll.documentView.frame) && drawer.place == 11, @"the list scrolls while a song is held at its edge");
    [first mouseUp:mouseAt(NSEventTypeLeftMouseUp, NSHeight(drawer.scroll.frame) + 30)];
    check([lastEdit() isEqual:(@{@"kind":@"move", @"after":@"l"})] && [order() isEqual:@"bcdefghijkla"], @"a song reaches the end of the list");
    CGFloat offset = drawer.scroll.contentView.bounds.origin.y;
    finishEdit(NULL);
    answer(songs);
    check(offset > 0 && drawer.scroll.contentView.bounds.origin.y == offset, @"reading the queue again does not scroll the list");

    first = row(11);
    [first mouseDown:mouseAt(NSEventTypeLeftMouseDown, 150)];
    [first mouseDragged:mouseAt(NSEventTypeLeftMouseDragged, 90)];
    before = edited.count;
    [notchHost setExpanded:NO animated:NO];
    check(!drawer.holding && edited.count == before && !drawer.scrollTimer, @"closing the notch puts a dragged song back");
    [notchHost setExpanded:YES animated:NO];
    [notchHost.upcoming performClick:nil];
    answer(songs);

    [row(2) mouseDown:mouseAt(NSEventTypeLeftMouseDown, 90)];
    [row(2) mouseUp:mouseAt(NSEventTypeLeftMouseUp, 90)];
    check([edited.lastObject[@"entry"] isEqual:@"c"] && [lastEdit() isEqual:@{@"kind":@"play"}] && drawer.rows.count == 12, @"a click plays the song");
    finishEdit(NULL);
    answer(@[songs[0]]);
    [row(0).remove performClick:nil];
    check(!drawer.rows.count && [drawer.message isEqual:@"Nothing else is in the queue."], @"removing the last song says that nothing follows");
    finishEdit("Test: refused");
    check([order() isEqual:@"a"] && !drawer.message.length, @"it comes back when the player refuses");
    finishEdit(NULL);
    [notchHost.upcoming performClick:nil];
}
// Lays the notch out without ever showing it, so that this can run while the Mac is in use.
static void answerSuggestions(NSDictionary *payload) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    deskody_notch_suggestions([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding].UTF8String);
    settle(.15);
}
static NSArray *suggestedSongs(NSString *name, NSUInteger count) {
    NSMutableArray *songs = [NSMutableArray new];
    for (NSUInteger i = 1; i <= count; i++) [songs addObject:@{@"kind":@"track", @"title":[NSString stringWithFormat:@"%@ %lu", name, (unsigned long)i],
        @"artist":@"Low Tide", @"detail":@"", @"url":[NSString stringWithFormat:@"https://music.youtube.com/watch?v=%@%05lu", [name substringToIndex:6], (unsigned long)i]}];
    return songs;
}
// The middle of a cover in the window.
static NSPoint onCover(NSUInteger index) {
    NSView *cover = notchHost.suggestions.covers[index];
    return [cover convertPoint:NSMakePoint(NSMidX(cover.bounds), NSMidY(cover.bounds)) toView:nil];
}
static BOOL titleClearsCovers(void) {
    return NSMaxX(notchHost.titleLabel.frame) < NSMinX(notchHost.suggestions.frame) && NSMaxX(notchHost.suggestions.frame) == 416
        && NSWidth(notchHost.titleLabel.frame) == NSWidth(notchHost.artistLabel.frame) && NSWidth(notchHost.titleLabel.frame) == NSWidth(notchHost.sourceLabel.frame);
}
static void testSuggestions(void) {
    suggested = [NSMutableArray new]; picked = [NSMutableArray new];
    DeskodyNotchSuggestions *view = notchHost.suggestions;
    NSMutableDictionary *player = fixture[@"status"][@"player"];
    [notchHost.drawer closeAnimated:NO];
    [notchHost setExpanded:NO animated:NO];
    [notchHost applySnapshot:fixture];
    CGFloat height = notchHost.openedRect.size.height;
    check(!suggested.count && view.hidden && NSWidth(notchHost.titleLabel.frame) == 315, @"without suggestions the title keeps the whole row");
    fixture[@"hasSuggestions"] = @YES;
    [notchHost applySnapshot:fixture];
    check(!suggested.count, @"a hidden notch asks for no suggestions");
    [notchHost setExpanded:YES animated:NO];
    [notchHost applySnapshot:fixture];
    check(suggested.count == 1 && [suggested[0][@"playerId"] isEqual:player[@"id"]], @"suggestions are asked for the player on screen, once");
    NSArray *songs = suggestedSongs(@"Harbour", 12);
    answerSuggestions(@{@"request":@([suggested[0][@"request"] unsignedIntegerValue] + 1), @"songs":songs});
    check(!view.covers.count, @"an answer to another question is ignored");
    answerSuggestions(@{@"request":suggested[0][@"request"], @"songs":songs});
    answerSuggestions(@{@"request":suggested[0][@"request"], @"urls":@[songs[0][@"url"], songs[2][@"url"]], @"artwork":coverFixture()});
    check(view.covers.count == 12 && NSWidth(view.frame) == 4 * 42 - 6 && titleClearsCovers(), @"covers fill the room beside the title");
    check(notchHost.openedRect.size.height == height, @"suggestions do not change the size of the notch");
    check(((DeskodyNotchSuggestion *)view.covers[0]).image.image.size.width > 0
        && ((DeskodyNotchSuggestion *)view.covers[0]).image.image != ((DeskodyNotchSuggestion *)view.covers[1]).image.image, @"covers arrive after the songs");
    check(reaches(view.covers[0]) && reaches(view.covers[3]), @"every visible cover receives clicks");
    check(reaches(notchHost.refresh) && NSMaxY(notchHost.refresh.frame) <= NSMinY(view.frame) && [notchHost.refresh.toolTip isEqual:@"Refresh"]
        && !NSIntersectsRect([notchHost.refresh convertRect:notchHost.refresh.bounds toView:nil], [notchHost.collapse convertRect:notchHost.collapse.bounds toView:nil]),
        @"a small button above the covers refreshes them");
    capture(@"/tmp/deskody-notch-suggestions.png");

    [view pointAt:onCover(1)];
    check([notchHost.titleLabel.stringValue isEqual:@"Harbour 2"] && [notchHost.artistLabel.stringValue isEqual:@"Low Tide"]
        && [notchHost.sourceLabel.stringValue isEqual:@"SUGGESTED SONG"], @"the song under the pointer is named in place of the current one");
    [notchHost applySnapshot:fixture];
    check([notchHost.titleLabel.stringValue isEqual:@"Harbour 2"] && NSWidth(view.frame) == 4 * 42 - 6, @"a new snapshot keeps that name and the covers in place");
    capture(@"/tmp/deskody-notch-suggestions-hover.png");
    [view pointAt:NSMakePoint(-1, -1)];
    check([notchHost.titleLabel.stringValue isEqual:player[@"track"]], @"the current song returns when the pointer leaves");

    NSString *track = player[@"track"];
    player[@"track"] = @"A song with a very long name that never ends anywhere";
    [notchHost applySnapshot:fixture];
    check(NSWidth(view.frame) == 3 * 42 - 6 && titleClearsCovers(), @"a long title leaves three covers");
    capture(@"/tmp/deskody-notch-suggestions-long.png");
    player[@"track"] = @"Oh"; NSString *source = player[@"name"]; player[@"name"] = @"Spotify";
    [notchHost applySnapshot:fixture];
    check(NSWidth(view.frame) == 5 * 42 - 6 && titleClearsCovers(), @"a short one leaves five");
    player[@"track"] = track; player[@"name"] = source;
    [notchHost applySnapshot:fixture];

    [view scrollTo:4 * 42 - 15 animated:NO];
    [view settle]; settle(.3);
    check(fabs(view.scroll.contentView.bounds.origin.x - 4 * 42) < 1, @"scrolling ends on whole covers");
    [view pointAt:onCover(4)];
    check([notchHost.titleLabel.stringValue isEqual:@"Harbour 5"], @"further songs are reached by scrolling");
    [view pointAt:NSMakePoint(-1, -1)];

    DeskodyNotchSuggestion *cover = (DeskodyNotchSuggestion *)view.covers[4];
    [cover playPressed:nil];
    check(picked.count == 1 && [picked[0] isEqual:(@{@"kind":@"track", @"title":@"Harbour 5", @"artist":@"Low Tide", @"url":songs[4][@"url"]})], @"a click plays the song like a search result");
    check(cover.starting && !cover.shade.hidden, @"its cover shows progress until it starts");
    [(DeskodyNotchSuggestion *)view.covers[5] playPressed:nil];
    check(picked.count == 1, @"another click waits for the first");
    finishEdit("Could not start");
    check(!cover.starting && [notchHost.errorLabel.stringValue isEqual:@"Could not start"], @"a failure is explained");
    NSMenu *menu = [cover menuForEvent:[NSEvent new]];
    check(menu.numberOfItems == 2 && cover.accessibilityCustomActions.count == 1, @"the menu and VoiceOver also offer the queue");
    [view menuWillOpen:menu];
    [notchHost updatePointer:NSMakePoint(-5000, -5000)];
    check(view.holding && !notchHost.closeTimer, @"an open menu keeps the notch open");
    [view menuDidClose:menu];
    [cover queuePressed:nil];
    check([picked.lastObject[@"queue"] isEqual:songs[4][@"url"]], @"a song joins the queue");
    finishEdit(NULL);
    check([notchHost.errorLabel.stringValue isEqual:@"Added to queue"], @"the notch confirms it");
    [notchHost showNotice:nil];
    player[@"canQueue"] = @NO;
    [notchHost applySnapshot:fixture];
    check([cover menuForEvent:[NSEvent new]].numberOfItems == 1 && !cover.accessibilityCustomActions.count, @"a player without a queue only plays");
    player[@"canQueue"] = @YES;

    [notchHost flowPressed:nil];
    check(!view.active && ![view hitTest:NSMakePoint(NSMidX(view.frame), NSMidY(view.frame))], @"covers take no clicks under another page");
    [notchHost flowPressed:nil];

    [view scrollTo:4 * 42 animated:NO];
    [notchHost.refresh performClick:nil];
    check(suggested.count == 2 && [suggested[1][@"more"] isEqual:@YES] && [suggested[0][@"more"] isEqual:@NO], @"the button asks for other songs");
    check(view.refreshing && !notchHost.refresh.enabled && view.covers.count == 12, @"it waits, and the covers stay meanwhile");
    capture(@"/tmp/deskody-notch-suggestions-refreshing.png");
    [notchHost.refresh performClick:nil];
    [notchHost applySnapshot:fixture];
    check(suggested.count == 2, @"another click waits for the answer");
    answerSuggestions(@{@"request":suggested[1][@"request"], @"error":@"Could not read"});
    check(notchHost.refresh.enabled && view.covers.count == 12 && [notchHost.errorLabel.stringValue isEqual:@"Could not read"], @"a failure the user waited for is explained");
    [notchHost.refresh performClick:nil];
    check(!notchHost.errorLabel.stringValue.length, @"trying again clears it");
    answerSuggestions(@{@"request":suggested[2][@"request"], @"songs":suggestedSongs(@"Valley", 12)});
    check(!view.refreshing && notchHost.refresh.enabled && view.scroll.contentView.bounds.origin.x == 0
        && [((DeskodyNotchSuggestion *)view.covers[0]).song[@"title"] isEqual:@"Valley 1"], @"the new ones replace the covers on screen");
    check(notchHost.openedRect.size.height == height, @"refreshing does not change the size of the notch");
    [suggested removeObjectsInRange:NSMakeRange(1, 2)];

    // Half an hour later.
    view.readAt -= 1801; view.askedAt -= 1801;
    [notchHost applySnapshot:fixture];
    check(suggested.count == 1, @"suggestions are not renewed while the notch is open");
    [view offerFor:player[@"id"] inUse:NO];
    check(suggested.count == 2, @"they are renewed while it is closed");
    [view offerFor:player[@"id"] inUse:YES];
    answerSuggestions(@{@"request":suggested[1][@"request"], @"songs":suggestedSongs(@"Meadow", 2)});
    check(view.covers.count == 12, @"new ones do not replace those on screen");
    [notchHost setExpanded:NO animated:NO];
    [notchHost setExpanded:YES animated:NO];
    check(view.covers.count == 2 && NSWidth(view.frame) == 2 * 42 - 6 && titleClearsCovers(), @"they are shown when the notch opens again");

    fixture[@"hasSuggestions"] = @NO;
    [notchHost applySnapshot:fixture];
    check(view.hidden && NSWidth(notchHost.titleLabel.frame) == 315, @"a player without suggestions leaves the row to the title");
    fixture[@"hasSuggestions"] = @YES;
    [notchHost applySnapshot:fixture];
    check(view.covers.count == 2 && suggested.count == 2, @"a player that was gone for a moment keeps its suggestions");
    NSString *identifier = player[@"id"];
    player[@"id"] = @"com.spotify.client";
    [notchHost applySnapshot:fixture];
    check(!view.covers.count && notchHost.refresh.hidden && suggested.count == 3, @"another player never shows the last one's suggestions");
    answerSuggestions(@{@"request":suggested[2][@"request"], @"error":@"Could not read"});
    [notchHost applySnapshot:fixture];
    check(!notchHost.errorLabel.stringValue.length && suggested.count == 3, @"a failure nobody waited for is silent and not repeated at once");
    view.askedAt -= 121;
    [notchHost applySnapshot:fixture];
    check(suggested.count == 4, @"it is tried again later");
    player[@"id"] = identifier; fixture[@"hasSuggestions"] = @NO;
    [notchHost applySnapshot:fixture];
}
static void testDrawer(void) {
    asked = [NSMutableArray new];
    fixture = [NSJSONSerialization JSONObjectWithData:[NSJSONSerialization dataWithJSONObject:@{
        @"settings":@{@"enabled":@YES, @"language":@"en", @"notchEnabled":@NO, @"rules":@[@{@"id":@"study", @"name":@"A rule with quite a long name for one row of the notch"}]},
        @"status":@{@"activeRule":@"study", @"manualOverride":@YES, @"keep":@{@"kept":@NO, @"music":@{@"title":@"Night Drive"}},
            @"player":@{@"id":@"browser:music.youtube.com", @"name":@"YouTube Music · Eklenti", @"track":@"Night Drive", @"artist":@"Chromatic City",
                @"trackId":@"aaaaaaaaaaa", @"duration":@196, @"position":@83, @"playing":@NO, @"liked":@NO, @"canSave":@YES, @"shuffle":@NO, @"repeat":@"off",
                @"canSeek":@YES, @"canNext":@YES, @"canPrevious":@YES, @"canPlay":@YES, @"canQueue":@YES, @"artwork":coverFixture()}},
        @"searchSource":@"YouTube Music", @"hasCollection":@YES, @"hasUpcoming":@YES, @"hasLyrics":@YES,
        @"translations":[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:@"locales/en.json"] options:0 error:nil]
    } options:0 error:nil] options:NSJSONReadingMutableContainers error:nil];
    check(deskody_notch_create(drawerAction), @"native notch created");
    [notchHost applySnapshot:fixture];
    [notchHost layoutOnScreen:NSScreen.screens.firstObject reset:YES];
    [notchHost setExpanded:YES animated:NO];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.2]];
    DeskodyNotchDrawer *drawer = notchHost.drawer;
    CGFloat closed = notchHost.notchSize.height + 172;
    check(!notchHost.panel.visible, @"the drawer is tested without showing the notch");
    check(notchHost.openedRect.size.height == closed && drawer.hidden && !asked.count, @"the notch opens with the player alone and asks for nothing");
    check(reaches(notchHost.upcoming) && reaches(notchHost.lyrics) && reaches(notchHost.keep) && reaches(notchHost.resume), @"every button in the rule's row receives clicks");
    // Where the player's cover and timeline begin and end.
    CGFloat middle = NSMidX(notchHost.body.bounds);
    check(NSMinX(notchHost.upcoming.frame) == 24 && NSMaxX(notchHost.lyrics.frame) == NSWidth(notchHost.body.bounds) - 24
        && NSWidth(notchHost.upcoming.frame) == NSWidth(notchHost.lyrics.frame), @"up next and lyrics mirror each other at both ends of the row");
    check(NSMaxX(notchHost.upcoming.frame) < NSMinX(notchHost.contextIcon.frame) && NSMaxX(notchHost.contextIcon.frame) <= NSMinX(notchHost.contextLabel.frame)
        && NSMaxX(notchHost.contextLabel.frame) <= NSMinX(notchHost.resume.frame) && NSMaxX(notchHost.resume.frame) <= NSMinX(notchHost.keep.frame)
        && NSMaxX(notchHost.keep.frame) < NSMinX(notchHost.lyrics.frame), @"a long rule name and its buttons fit between them");
    capture(@"/tmp/deskody-notch-drawer-closed.png");

    NSMutableDictionary *rule = fixture[@"settings"][@"rules"][0];
    NSString *longName = rule[@"name"];
    rule[@"name"] = @"Study";
    [notchHost applySnapshot:fixture];
    check(fabs((NSMinX(notchHost.contextIcon.frame) + NSMaxX(notchHost.keep.frame)) / 2 - middle) <= 1, @"a short rule name sits in the middle with its buttons");
    capture(@"/tmp/deskody-notch-row-youtube.png");
    fixture[@"hasLyrics"] = @NO;
    [notchHost applySnapshot:fixture];
    check(notchHost.lyrics.hidden && !notchHost.upcoming.hidden && NSMinX(notchHost.upcoming.frame) == 24, @"Spotify shows up next alone, in the same place");
    check(NSMaxX(notchHost.keep.frame) == 420 && NSMinX(notchHost.contextIcon.frame) > middle && reaches(notchHost.keep), @"the rule takes the end that lyrics leave free");
    capture(@"/tmp/deskody-notch-row-spotify.png");
    rule[@"name"] = longName;
    [notchHost applySnapshot:fixture];
    check(NSMaxX(notchHost.upcoming.frame) < NSMinX(notchHost.contextIcon.frame) && NSMaxX(notchHost.keep.frame) == 420, @"a long rule name stops at up next");
    fixture[@"hasLyrics"] = @YES;

    fixture[@"settings"][@"enabled"] = @NO;
    [notchHost applySnapshot:fixture];
    check(notchHost.openedRect.size.height == closed && reaches(notchHost.upcoming) && notchHost.contextLabel.hidden, @"both stay available while flow control is off");
    fixture[@"hasUpcoming"] = fixture[@"hasLyrics"] = @NO;
    [notchHost applySnapshot:fixture];
    check(notchHost.openedRect.size.height == closed - 24 && notchHost.upcoming.hidden && notchHost.lyrics.hidden, @"a player that offers neither keeps the smaller notch");
    fixture[@"hasUpcoming"] = fixture[@"hasLyrics"] = fixture[@"settings"][@"enabled"] = @YES;
    [notchHost applySnapshot:fixture];

    [notchHost.upcoming performClick:nil];
    check(asked.count == 1 && [asked[0][@"kind"] isEqual:@"upcoming"] && [asked[0][@"playerId"] isEqual:@"browser:music.youtube.com"], @"the queue is read when its button is pressed");
    check(!drawer.hidden && [drawer.message isEqual:@"Loading…"] && notchHost.openedRect.size.height > closed && fitsCanvas(), @"the notch grows below the player at once");
    check(notchHost.play.enabled && notchHost.body.layer.opacity == 1, @"the player stays in place and usable");
    NSMutableArray *songs = [NSMutableArray new];
    for (NSUInteger i = 1; i <= 12; i++) [songs addObject:@{@"kind":@"track", @"title":[NSString stringWithFormat:i == 2 ? @"A song title that is far too long to fit into one row of the notch %lu" : @"Rainy Window %lu", (unsigned long)i],
        @"artist":@"Low Tide", @"detail":@"", @"url":[NSString stringWithFormat:@"https://music.youtube.com/watch?v=next%lu", (unsigned long)i]}];
    answerDrawer(@{@"request":@([asked[0][@"request"] unsignedIntegerValue] + 7), @"error":@"another answer"});
    check([drawer.message isEqual:@"Loading…"], @"an answer to another question is dropped");
    answerDrawer(@{@"request":asked[0][@"request"], @"upcoming":songs});
    check(drawer.rows.count == 12 && !drawer.message.length && drawer.desiredHeight < 200 && fitsCanvas(), @"upcoming songs show four and a half rows");
    check([drawer.rows[0].accessibilityLabel isEqual:@"Rainy Window 1, Low Tide"], @"a song is read out with its artist");
    ((DeskodyNotchSong *)drawer.rows[1]).pointed = YES;
    check([drawer.rows[1].accessibilityRole isEqual:NSAccessibilityStaticTextRole] && ((DeskodyNotchSong *)drawer.rows[1]).remove.hidden && ![(DeskodyNotchSong *)drawer.rows[1] menuForEvent:[NSEvent new]],
        @"a queue that cannot be changed stays information");
    answerDrawer(@{@"request":asked[0][@"request"], @"urls":@[songs[0][@"url"], songs[2][@"url"]], @"artwork":coverFixture()});
    capture(@"/tmp/deskody-notch-upcoming.png");
    [notchHost applySnapshot:fixture];
    check(asked.count == 1, @"a new sample of the same song asks nothing");
    fixture[@"status"][@"error"] = @"Test: something failed";
    [notchHost applySnapshot:fixture];
    check(fitsCanvas() && NSMinY(drawer.frame) >= NSMaxY(notchHost.errorLabel.frame), @"an error moves the drawer down and still fits");
    [fixture[@"status"] removeObjectForKey:@"error"];
    fixture[@"status"][@"player"][@"trackId"] = @"bbbbbbbbbbb";
    [notchHost applySnapshot:fixture];
    check(asked.count == 2 && drawer.rows.count == 12, @"the next song reads the queue again and keeps the list meanwhile");
    answerDrawer(@{@"request":asked[1][@"request"], @"upcoming":@[]});
    check(!drawer.rows.count && [drawer.message isEqual:@"Nothing else is in the queue."], @"an empty queue says so");

    [notchHost.lyrics performClick:nil];
    check(asked.count == 3 && [asked[2][@"kind"] isEqual:@"lyrics"] && [asked[2][@"trackId"] isEqual:@"bbbbbbbbbbb"], @"lyrics are asked for the song on screen");
    answerDrawer(@{@"request":asked[1][@"request"], @"upcoming":songs});
    check(!drawer.rows.count, @"a late queue does not replace the lyrics");
    NSMutableArray *lines = [NSMutableArray new];
    for (NSUInteger i = 1; i <= 40; i++) [lines addObject:i % 5 ? [NSString stringWithFormat:@"Example line %lu of a song that does not exist", (unsigned long)i] : @""];
    answerDrawer(@{@"request":asked[2][@"request"], @"lyrics":@{@"text":[lines componentsJoinedByString:@"\n"], @"source":@"Source: Example"}});
    check([drawer.words.stringValue hasPrefix:@"Example line 1 "] && !drawer.message.length && fitsCanvas(), @"lyrics fill the drawer");
    check(NSHeight(drawer.words.frame) > 40 * 14, @"every line of the lyrics can be reached by scrolling");
    capture(@"/tmp/deskody-notch-lyrics.png");
    fixture[@"status"][@"player"][@"trackId"] = @"ccccccccccc";
    [notchHost applySnapshot:fixture];
    check(asked.count == 4 && !drawer.words.stringValue.length && [drawer.message isEqual:@"Loading…"], @"another song never shows the words of the last one");
    answerDrawer(@{@"request":asked[3][@"request"], @"lyrics":@{@"text":@"", @"source":@""}});
    check([drawer.message isEqual:@"YouTube Music has no lyrics for this song."], @"a song without lyrics says so");
    [notchHost.lyrics performClick:nil];
    check(!drawer.kind && notchHost.openedRect.size.height == closed, @"the same button closes the drawer");
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.5]];
    check(drawer.hidden && !drawer.message.length, @"a closed drawer keeps nothing");
    [notchHost.lyrics performClick:nil];
    answerDrawer(@{@"request":asked.lastObject[@"request"], @"error":@"Reload Deskody Bridge in your browser and refresh the page"});
    check([drawer.message hasPrefix:@"Reload"] && fitsCanvas(), @"a failure is explained in the drawer");
    capture(@"/tmp/deskody-notch-drawer-error.png");
    fixture[@"hasLyrics"] = @NO;
    [notchHost applySnapshot:fixture];
    check(drawer.hidden && notchHost.openedRect.size.height == closed, @"a player without lyrics closes them");

    [notchHost.upcoming performClick:nil];
    NSUInteger before = asked.count;
    [notchHost flowPressed:nil];
    check(notchHost.showingRules && notchHost.body.layer.opacity == 0, @"another page covers the player and its drawer");
    [notchHost flowPressed:nil];
    check(asked.count == before + 1 && !drawer.hidden && notchHost.openedRect.size.height > closed, @"coming back reads the queue again");
    [notchHost setExpanded:NO animated:NO];
    fixture[@"status"][@"player"][@"trackId"] = @"ddddddddddd";
    [notchHost applySnapshot:fixture];
    [notchHost setExpanded:YES animated:NO];
    check(asked.count == before + 1 && drawer.hidden && notchHost.openedRect.size.height == closed, @"the notch opens with the player alone again");
    testQueue();
    testSuggestions();
    deskody_notch_destroy();
}
int main(int argc, const char **argv) { @autoreleasepool {
    [NSApplication sharedApplication]; [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    if (argc > 1 && !strcmp(argv[1], "--drawer")) { testDrawer(); return 0; }
    NotchTest *test = [NotchTest new]; if (argc>1) test.expected = atoi(argv[1]); NSApp.delegate = test;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 36*NSEC_PER_SEC),dispatch_get_main_queue(),^{ check(NO,@"notch test timed out"); });
    [NSApp run]; return 0;
} }
