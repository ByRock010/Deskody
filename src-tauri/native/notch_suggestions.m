#import <QuartzCore/QuartzCore.h>
#import "notch_shared.h"
#import "notch_suggestions.h"

static const CGFloat dnSuggestedSize = 36, dnSuggestedStep = 42;
// The browser reads the home page it already shows; Spotify needs several commands.
static const NSTimeInterval dnSuggestedPageAge = 600, dnSuggestedAge = 1800, dnSuggestedRetry = 120;
static NSString *dnSuggestedText(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }

@class DeskodyNotchSuggestion;
@interface DeskodyNotchSuggestions () <NSMenuDelegate>
- (NSString *)text:(NSString *)key;
- (void)play:(DeskodyNotchSuggestion *)cover;
@end

@interface DeskodyNotchSuggestion : NSView
@property(copy) NSDictionary *song;
@property(strong) NSImageView *image;
@property(strong) NSView *shade;
@property(strong) NSImageView *symbol;
@property(strong) NSProgressIndicator *spinner;
@property(weak) DeskodyNotchSuggestions *owner;
@property(nonatomic) BOOL pointed;
@property(nonatomic) BOOL starting;
@property BOOL pressed;
@end
@implementation DeskodyNotchSuggestion
- (instancetype)initWithSong:(NSDictionary *)song owner:(DeskodyNotchSuggestions *)owner {
    if (!(self = [super initWithFrame:NSMakeRect(0, 0, dnSuggestedSize, dnSuggestedSize)])) return nil;
    _owner = owner;
    _song = [song copy];
    self.wantsLayer = YES;
    self.layer.cornerRadius = 7;
    self.layer.masksToBounds = YES;
    _image = [[NSImageView alloc] initWithFrame:self.bounds];
    _image.contentTintColor = dnInk(.4);
    _image.image = [NSImage imageWithSystemSymbolName:@"music.note" accessibilityDescription:nil];
    [self addSubview:_image];
    _shade = [[NSView alloc] initWithFrame:self.bounds];
    _shade.wantsLayer = YES;
    _shade.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:.55].CGColor;
    _shade.hidden = YES;
    [self addSubview:_shade];
    _symbol = [[NSImageView alloc] initWithFrame:NSInsetRect(self.bounds, 10, 10)];
    _symbol.image = [NSImage imageWithSystemSymbolName:@"play.fill" accessibilityDescription:nil];
    _symbol.contentTintColor = NSColor.whiteColor;
    [_shade addSubview:_symbol];
    _spinner = [[NSProgressIndicator alloc] initWithFrame:NSInsetRect(self.bounds, 10, 10)];
    _spinner.style = NSProgressIndicatorStyleSpinning;
    _spinner.controlSize = NSControlSizeSmall;
    _spinner.displayedWhenStopped = NO;
    _spinner.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    [_shade addSubview:_spinner];
    NSString *title = dnSuggestedText(song[@"title"]), *artist = dnSuggestedText(song[@"artist"]);
    [self setAccessibilityElement:YES];
    [self setAccessibilityRole:NSAccessibilityButtonRole];
    [self setAccessibilityLabel:artist.length ? [NSString stringWithFormat:@"%@, %@", title, artist] : title];
    [self setAccessibilityChildren:@[]];
    self.toolTip = self.accessibilityLabel;
    return self;
}
- (void)applyInk { self.layer.backgroundColor = dnLayerInk(self, dnInk(.08)); }
- (void)viewDidMoveToWindow { [super viewDidMoveToWindow]; if (self.window) [self applyInk]; }
- (void)viewDidChangeEffectiveAppearance { [super viewDidChangeEffectiveAppearance]; [self applyInk]; }
- (void)updateShade {
    self.shade.hidden = !self.pointed && !self.starting;
    self.symbol.hidden = self.starting;
    if (self.starting) [self.spinner startAnimation:nil]; else [self.spinner stopAnimation:nil];
}
- (void)setPointed:(BOOL)pointed { _pointed = pointed; [self updateShade]; }
- (void)setStarting:(BOOL)starting { _starting = starting; [self updateShade]; }
- (void)showImage:(NSImage *)image {
    self.image.imageScaling = NSImageScaleAxesIndependently;
    self.image.image = image;
}
- (void)playPressed:(id)sender { [self.owner play:self]; }
- (BOOL)queuePressed:(id)sender { if (self.owner.onQueue) self.owner.onQueue(self.song); return YES; }
- (BOOL)accessibilityPerformPress { [self playPressed:nil]; return YES; }
- (NSArray<NSAccessibilityCustomAction *> *)accessibilityCustomActions {
    return self.owner.canQueue ? @[[[NSAccessibilityCustomAction alloc] initWithName:[self.owner text:@"Sıraya ekle"]
        target:self selector:@selector(queuePressed:)]] : @[];
}
- (NSMenu *)menuForEvent:(NSEvent *)event {
    NSMenu *menu = [NSMenu new];
    menu.autoenablesItems = NO;
    menu.delegate = self.owner;
    [menu addItemWithTitle:[self.owner text:@"Şimdi çal"] action:@selector(playPressed:) keyEquivalent:@""].target = self;
    if (self.owner.canQueue)
        [menu addItemWithTitle:[self.owner text:@"Sıraya ekle"] action:@selector(queuePressed:) keyEquivalent:@""].target = self;
    return menu;
}
- (NSView *)hitTest:(NSPoint)point { return [super hitTest:point] ? self : nil; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)mouseDown:(NSEvent *)event { self.pressed = YES; }
- (void)mouseUp:(NSEvent *)event {
    BOOL pressed = self.pressed;
    self.pressed = NO;
    if (pressed && NSPointInRect([self convertPoint:event.locationInWindow fromView:nil], self.bounds)) [self playPressed:nil];
}
@end

@interface DeskodyNotchSuggestions ()
@property(copy) NSString *player;
@property NSUInteger request;
// When this player's suggestions were asked for and read; zero for never.
@property NSTimeInterval askedAt;
@property NSTimeInterval readAt;
@property BOOL inUse;
// Read while the earlier ones are on screen.
@property(copy) NSArray<NSDictionary *> *waiting;
@property(strong) NSCache<NSString *, NSImage *> *images;
@property BOOL menuOpen;
@end
@implementation DeskodyNotchSuggestions
- (BOOL)isFlipped { return YES; }
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _covers = @[];
    _maximum = 5;
    _images = [NSCache new];
    _images.countLimit = 60;
    _scroll = [[NSScrollView alloc] initWithFrame:self.bounds];
    _scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _scroll.drawsBackground = NO;
    _scroll.automaticallyAdjustsContentInsets = NO;
    _scroll.verticalScrollElasticity = NSScrollElasticityNone;
    _scroll.documentView = [[NSView alloc] initWithFrame:NSZeroRect];
    [self addSubview:_scroll];
    [_scroll addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveAlways | NSTrackingInVisibleRect owner:self userInfo:nil]];
    _scroll.contentView.postsBoundsChangedNotifications = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateHover)
        name:NSViewBoundsDidChangeNotification object:_scroll.contentView];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(settle)
        name:NSScrollViewDidEndLiveScrollNotification object:_scroll];
    [self setAccessibilityElement:YES];
    [self setAccessibilityRole:NSAccessibilityGroupRole];
    return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (NSString *)text:(NSString *)key { return self.translate ? self.translate(key) : key; }
- (BOOL)holding { return self.menuOpen; }
- (NSView *)hitTest:(NSPoint)point { return self.active ? [super hitTest:point] : nil; }
- (void)setActive:(BOOL)active {
    if (_active == active) return;
    _active = active;
    [self updateHover];
}
- (void)changed { if (self.onChange) self.onChange(); }

- (void)offerFor:(NSString *)player inUse:(BOOL)inUse {
    self.inUse = inUse;
    // The player may only be gone for a moment. Its suggestions stay valid.
    self.hidden = !player;
    if (!player) return;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (![player isEqual:self.player]) {
        self.player = player;
        self.waiting = nil;
        self.askedAt = self.readAt = 0;
        _refreshing = _answered = NO;
        [self showSongs:@[]];
    }
    NSTimeInterval age = [player hasPrefix:@"browser:"] ? dnSuggestedPageAge : dnSuggestedAge;
    BOOL needed = !self.readAt || (!inUse && now - self.readAt > age);
    if (!needed || (self.askedAt && now - self.askedAt < dnSuggestedRetry)) return;
    [self ask:NO];
}
- (void)ask:(BOOL)more {
    self.askedAt = NSProcessInfo.processInfo.systemUptime;
    self.request++;
    BOOL changed = _refreshing != more;
    _refreshing = more;
    if (self.onRequest) self.onRequest(self.request, more);
    if (changed) [self changed];
}
- (void)refresh { if (self.player && !self.refreshing) [self ask:YES]; }
- (void)receive:(NSDictionary *)payload {
    if ([payload[@"request"] unsignedIntegerValue] != self.request) return;
    NSString *artwork = dnSuggestedText(payload[@"artwork"]);
    if (artwork.length) { [self receiveCover:artwork urls:payload[@"urls"]]; return; }
    BOOL wanted = self.refreshing;
    _refreshing = NO;
    _answered = YES;
    if (![payload[@"songs"] isKindOfClass:NSArray.class]) {
        if (!wanted) return;
        [self changed];
        if (self.onError) self.onError(dnSuggestedText(payload[@"error"]));
        return;
    }
    NSMutableArray *songs = [NSMutableArray new];
    for (NSDictionary *song in payload[@"songs"]) {
        if (![song isKindOfClass:NSDictionary.class] || !dnSuggestedText(song[@"url"]).length) continue;
        // Exactly what is remembered about music the user picked.
        NSMutableDictionary *kept = [NSMutableDictionary new];
        for (NSString *key in @[@"kind", @"title", @"artist", @"url"]) kept[key] = dnSuggestedText(song[key]);
        [songs addObject:kept];
    }
    self.readAt = NSProcessInfo.processInfo.systemUptime;
    // Nothing changes under the pointer, unless the user asked for it.
    if (self.inUse && self.covers.count && !wanted) self.waiting = songs;
    else [self showSongs:songs];
    if (wanted) { [self scrollTo:0 animated:NO]; [self changed]; }
}
- (void)begin {
    if (self.waiting) [self showSongs:self.waiting];
    [self scrollTo:0 animated:NO];
}
- (void)showSongs:(NSArray<NSDictionary *> *)songs {
    self.waiting = nil;
    if ([songs isEqual:[self.covers valueForKey:@"song"]]) return;
    for (NSView *cover in self.covers) [cover removeFromSuperview];
    NSMutableArray *covers = [NSMutableArray new];
    for (NSDictionary *song in songs) {
        DeskodyNotchSuggestion *cover = [[DeskodyNotchSuggestion alloc] initWithSong:song owner:self];
        [cover setFrameOrigin:NSMakePoint(covers.count * dnSuggestedStep, 0)];
        [self.scroll.documentView addSubview:cover];
        [covers addObject:cover];
    }
    _covers = covers;
    [self.scroll.documentView setFrameSize:NSMakeSize(MAX(0, covers.count * dnSuggestedStep - (dnSuggestedStep - dnSuggestedSize)), dnSuggestedSize)];
    [self scrollTo:0 animated:NO];
    [self setAccessibilityLabel:[self text:@"Önerilen şarkılar"]];
    [self applyImages];
    [self updateHover];
    [self changed];
}
- (CGFloat)widthIn:(CGFloat)room {
    if (self.hidden || !self.covers.count) return 0;
    CGFloat gap = dnSuggestedStep - dnSuggestedSize;
    NSUInteger fitting = (NSUInteger)MAX(3, MIN(self.maximum, floor((room + gap) / dnSuggestedStep)));
    return MIN(fitting, self.covers.count) * dnSuggestedStep - gap;
}

- (void)scrollTo:(CGFloat)x animated:(BOOL)animated {
    NSClipView *clip = self.scroll.contentView;
    if (!animated || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        [clip scrollToPoint:NSMakePoint(x, 0)];
        [self.scroll reflectScrolledClipView:clip];
        return;
    }
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = .18;
        [clip.animator setBoundsOrigin:NSMakePoint(x, 0)];
    }];
}
// Whole covers after a scroll.
- (void)settle {
    CGFloat last = MAX(0, self.scroll.documentView.frame.size.width - self.scroll.contentView.bounds.size.width);
    CGFloat x = MIN(last, MAX(0, round(self.scroll.contentView.bounds.origin.x / dnSuggestedStep) * dnSuggestedStep));
    if (fabs(x - self.scroll.contentView.bounds.origin.x) > .5) [self scrollTo:x animated:YES];
}
- (void)mouseEntered:(NSEvent *)event { [self updateHover]; }
- (void)mouseMoved:(NSEvent *)event { [self updateHover]; }
- (void)mouseExited:(NSEvent *)event { [self updateHover]; }
- (void)updateHover {
    if (self.menuOpen) return;
    [self pointAt:self.window ? [self.window convertPointFromScreen:NSEvent.mouseLocation] : NSMakePoint(-1, -1)];
}
- (void)pointAt:(NSPoint)point {
    BOOL inside = self.active && !self.hidden && NSPointInRect([self convertPoint:point fromView:nil], self.bounds);
    NSPoint local = [self.scroll.documentView convertPoint:point fromView:nil];
    NSDictionary *song = nil;
    for (DeskodyNotchSuggestion *cover in self.covers) {
        BOOL pointed = inside && NSPointInRect(local, cover.frame);
        if (cover.pointed != pointed) cover.pointed = pointed;
        if (pointed) song = cover.song;
    }
    if (song == self.pointed || [song isEqual:self.pointed]) return;
    _pointed = song;
    [self changed];
}
- (void)menuWillOpen:(NSMenu *)menu { self.menuOpen = YES; }
- (void)menuDidClose:(NSMenu *)menu {
    self.menuOpen = NO;
    [self updateHover];
    // The chosen action is sent after this.
    __weak DeskodyNotchSuggestions *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{ if (weakSelf.onRelease) weakSelf.onRelease(); });
}
- (void)play:(DeskodyNotchSuggestion *)cover {
    if (!self.onPlay || !self.onPlay(cover.song)) return;
    cover.starting = YES;
}
- (void)finishPlay {
    for (DeskodyNotchSuggestion *cover in self.covers) if (cover.starting) cover.starting = NO;
}

- (void)applyImages {
    for (DeskodyNotchSuggestion *cover in self.covers) {
        NSImage *image = [self.images objectForKey:cover.song[@"url"]];
        if (image) [cover showImage:image];
    }
}
- (void)receiveCover:(NSString *)artwork urls:(id)urls {
    if (![urls isKindOfClass:NSArray.class]) return;
    __weak DeskodyNotchSuggestions *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSImage *image = dnSquareCover(artwork);
        if (!image) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            for (id url in urls) if ([url isKindOfClass:NSString.class]) [weakSelf.images setObject:image forKey:url];
            [weakSelf applyImages];
        });
    });
}
@end
