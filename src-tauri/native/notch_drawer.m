#import <QuartzCore/QuartzCore.h>
#import "notch_drawer.h"
#import "notch_shared.h"

static const CGFloat dnDrawerMargin = 24, dnDrawerTop = 9, dnDrawerBottom = 12;
static const CGFloat dnSongHeight = 36, dnWordsHeight = 184;
// The highlight of a row reaches past the content, which stays in line with the player.
static const CGFloat dnRowInset = 8;

static NSString *dnDrawerText(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
static NSTextField *dnDrawerLabel(NSView *parent, NSRect frame, CGFloat size, NSFontWeight weight, CGFloat alpha) {
    NSTextField *label = [NSTextField labelWithString:@""];
    label.frame = frame;
    label.font = [NSFont systemFontOfSize:size weight:weight];
    label.textColor = dnInk(alpha);
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    [parent addSubview:label];
    return label;
}

@interface DeskodyNotchPage : NSView
@end
@implementation DeskodyNotchPage
- (BOOL)isFlipped { return YES; }
@end

@interface DeskodyNotchSongButton : NSButton
@end
@implementation DeskodyNotchSongButton
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)acceptsFirstResponder { return NO; }
- (BOOL)needsPanelToBecomeKey { return NO; }
@end

@class DeskodyNotchSong;
@interface DeskodyNotchDrawer () <NSMenuDelegate>
- (NSString *)text:(NSString *)key;
- (void)play:(DeskodyNotchSong *)row;
- (void)remove:(DeskodyNotchSong *)row;
- (void)move:(DeskodyNotchSong *)row to:(NSUInteger)index;
- (void)drag:(DeskodyNotchSong *)row from:(NSPoint)start to:(NSPoint)point;
- (void)drop;
@end

// One song that follows. Without an entry it is information, not a control.
@interface DeskodyNotchSong : DeskodyNotchPage
@property(copy) NSString *url;
@property(copy) NSString *entry;
@property(strong) NSImageView *cover;
// Over the cover while the pointer is on the row.
@property(strong) NSView *playShade;
@property(strong) NSButton *next;
@property(strong) NSButton *remove;
@property(strong) NSImageView *handle;
@property(strong) NSArray<NSTextField *> *labels;
@property(weak) DeskodyNotchDrawer *drawer;
@property(nonatomic) NSUInteger index;
@property(nonatomic) NSUInteger count;
@property(nonatomic) BOOL pointed;
@property(nonatomic) BOOL lifted;
@property NSPoint pressedAt;
@property BOOL pressed;
@end
@implementation DeskodyNotchSong
- (instancetype)initWithFrame:(NSRect)frame song:(NSDictionary *)song drawer:(DeskodyNotchDrawer *)drawer {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.wantsLayer = YES;
    self.layer.cornerRadius = 9;
    _drawer = drawer;
    _url = [dnDrawerText(song[@"url"]) copy];
    _entry = [dnDrawerText(song[@"entry"]) copy];
    NSString *title = dnDrawerText(song[@"title"]), *artist = dnDrawerText(song[@"artist"]);
    CGFloat height = frame.size.height, right = frame.size.width;
    _cover = [[NSImageView alloc] initWithFrame:NSMakeRect(dnRowInset, (height - 28) / 2, 28, 28)];
    _cover.wantsLayer = YES;
    _cover.layer.cornerRadius = 5;
    _cover.layer.masksToBounds = YES;
    _cover.contentTintColor = dnInk(.4);
    _cover.image = [NSImage imageWithSystemSymbolName:@"music.note" accessibilityDescription:nil];
    [self addSubview:_cover];
    CGFloat text = dnRowInset + 38;
    NSTextField *titleLabel = dnDrawerLabel(self, NSMakeRect(text, artist.length ? 2 : 9, 0, 17), 12.5, NSFontWeightMedium, 1);
    NSTextField *artistLabel = dnDrawerLabel(self, NSMakeRect(text, 19, 0, 14), 10.5, NSFontWeightRegular, .5);
    titleLabel.stringValue = title;
    artistLabel.stringValue = artist;
    _labels = @[titleLabel, artistLabel];
    [self setAccessibilityElement:YES];
    [self setAccessibilityRole:_entry.length ? NSAccessibilityButtonRole : NSAccessibilityStaticTextRole];
    [self setAccessibilityLabel:artist.length ? [NSString stringWithFormat:@"%@, %@", title, artist] : title];
    [self setAccessibilityChildren:@[]];
    self.toolTip = self.accessibilityLabel;
    _playShade = [[NSView alloc] initWithFrame:_cover.frame];
    _playShade.wantsLayer = YES;
    _playShade.layer.cornerRadius = 5;
    _playShade.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:.6].CGColor;
    NSImageView *play = [[NSImageView alloc] initWithFrame:NSInsetRect(_playShade.bounds, 7, 7)];
    play.image = [NSImage imageWithSystemSymbolName:@"play.fill" accessibilityDescription:nil];
    play.contentTintColor = NSColor.whiteColor;
    [_playShade addSubview:play];
    [self addSubview:_playShade];
    _handle = [[NSImageView alloc] initWithFrame:NSMakeRect(right - 28, (height - 14) / 2, 14, 14)];
    _handle.image = [NSImage imageWithSystemSymbolName:@"line.3.horizontal" accessibilityDescription:nil]
        ?: [NSImage imageWithSystemSymbolName:@"line.horizontal.3" accessibilityDescription:nil];
    _handle.contentTintColor = dnInk(.5);
    [self addSubview:_handle];
    _remove = [self buttonAt:right - 60 symbol:@"xmark" action:@selector(removePressed:) help:@"Sıradan çıkar"];
    _next = [self buttonAt:right - 87 symbol:@"text.line.first.and.arrowtriangle.forward" action:@selector(nextPressed:) help:@"Hemen sonra çal"];
    [self updateControls];
    return self;
}
- (NSButton *)buttonAt:(CGFloat)x symbol:(NSString *)symbol action:(SEL)action help:(NSString *)help {
    DeskodyNotchSongButton *button = [[DeskodyNotchSongButton alloc] initWithFrame:NSMakeRect(x, (self.bounds.size.height - 26) / 2, 26, 26)];
    button.bordered = NO;
    button.title = @"";
    button.imagePosition = NSImageOnly;
    button.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    button.contentTintColor = dnInk(.75);
    button.target = self;
    button.action = action;
    button.toolTip = [self.drawer text:help];
    [button setAccessibilityLabel:button.toolTip];
    [self addSubview:button];
    return button;
}
- (BOOL)editable { return self.entry.length > 0; }
- (void)setPointed:(BOOL)pointed { if (_pointed == pointed) return; _pointed = pointed; [self updateControls]; }
- (void)setLifted:(BOOL)lifted {
    _lifted = lifted;
    // Above its neighbours without leaving the view tree, which would end the drag.
    self.layer.zPosition = lifted ? 1 : 0;
    [self updateControls];
}
- (void)placeAt:(NSUInteger)index of:(NSUInteger)count {
    self.index = index;
    self.count = count;
    [self updateControls];
    if (![self editable]) return;
    NSMutableArray *actions = [NSMutableArray new];
    for (NSArray *choice in [self choices]) {
        if ([choice[1] isEqual:@"playPressed:"]) continue;
        [actions addObject:[[NSAccessibilityCustomAction alloc] initWithName:choice[0] target:self selector:NSSelectorFromString(choice[1])]];
    }
    [self setAccessibilityCustomActions:actions];
}
- (void)updateControls {
    BOOL shown = [self editable] && (self.pointed || self.lifted);
    // A lifted song covers the ones below it.
    self.layer.backgroundColor = dnLayerInk(self, self.lifted ? dnLiftedInk() : dnInk(shown ? .11 : 0));
    self.cover.layer.backgroundColor = dnLayerInk(self, dnInk(.08));
    self.playShade.hidden = !shown || self.lifted;
    self.handle.hidden = !shown;
    self.remove.hidden = !shown || self.lifted;
    // The first song already plays next.
    self.next.hidden = self.remove.hidden || self.index == 0;
    CGFloat right = !self.next.hidden ? 91 : !self.remove.hidden ? 64 : shown ? 34 : dnRowInset + 6;
    for (NSTextField *label in self.labels) {
        NSRect frame = label.frame;
        frame.size.width = self.bounds.size.width - frame.origin.x - right;
        label.frame = frame;
    }
}
- (void)viewDidMoveToWindow { [super viewDidMoveToWindow]; if (self.window) [self updateControls]; }
- (void)viewDidChangeEffectiveAppearance { [super viewDidChangeEffectiveAppearance]; [self updateControls]; }
// What the menu and VoiceOver offer: name and action.
- (NSArray<NSArray<NSString *> *> *)choices {
    NSMutableArray *choices = [NSMutableArray new];
    [choices addObject:@[[self.drawer text:@"Şimdi çal"], @"playPressed:"]];
    if (self.index > 0) {
        [choices addObject:@[[self.drawer text:@"Hemen sonra çal"], @"nextPressed:"]];
        [choices addObject:@[[self.drawer text:@"Yukarı taşı"], @"upPressed:"]];
    }
    if (self.index + 1 < self.count) [choices addObject:@[[self.drawer text:@"Aşağı taşı"], @"downPressed:"]];
    [choices addObject:@[[self.drawer text:@"Sıradan çıkar"], @"removePressed:"]];
    return choices;
}
- (BOOL)playPressed:(id)sender { [self.drawer play:self]; return YES; }
- (BOOL)nextPressed:(id)sender { [self.drawer move:self to:0]; return YES; }
- (BOOL)upPressed:(id)sender { if (self.index) [self.drawer move:self to:self.index - 1]; return YES; }
- (BOOL)downPressed:(id)sender { [self.drawer move:self to:self.index + 1]; return YES; }
- (BOOL)removePressed:(id)sender { [self.drawer remove:self]; return YES; }
- (BOOL)accessibilityPerformPress { return [self editable] && [self playPressed:nil]; }
- (NSMenu *)menuForEvent:(NSEvent *)event {
    if (![self editable]) return nil;
    NSMenu *menu = [NSMenu new];
    menu.autoenablesItems = NO;
    menu.delegate = self.drawer;
    for (NSArray *choice in [self choices])
        [menu addItemWithTitle:choice[0] action:NSSelectorFromString(choice[1]) keyEquivalent:@""].target = self;
    return menu;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (NSView *)hitTest:(NSPoint)point {
    NSView *hit = [super hitTest:point];
    return !hit || [hit isKindOfClass:DeskodyNotchSongButton.class] ? hit : self;
}
// A click plays the song; the whole row can be dragged.
- (void)mouseDown:(NSEvent *)event {
    self.pressed = [self editable];
    self.pressedAt = event.locationInWindow;
}
- (void)mouseDragged:(NSEvent *)event {
    if (!self.pressed) return;
    if (self.lifted || fabs(event.locationInWindow.y - self.pressedAt.y) > 4)
        [self.drawer drag:self from:self.pressedAt to:event.locationInWindow];
}
- (void)mouseUp:(NSEvent *)event {
    BOOL pressed = self.pressed;
    self.pressed = NO;
    if (self.lifted) [self.drawer drop];
    else if (pressed && NSPointInRect([self convertPoint:event.locationInWindow fromView:nil], self.bounds)) [self.drawer play:self];
}
@end

@interface DeskodyNotchDrawer ()
@property(readwrite, copy) NSString *kind;
@property(copy) NSString *song;
@property NSUInteger request;
@property(strong) CALayer *line;
@property(strong) NSTextField *messageLabel;
@property(strong) NSTextField *sourceLabel;
@property(strong) NSScrollView *scroll;
@property(strong) NSCache<NSString *, NSImage *> *covers;
// The song during which the queue was read.
@property(copy) NSString *listedSong;
// A change on its way, and the order before it.
@property BOOL editing;
@property(copy) NSArray<DeskodyNotchSong *> *before;
@property(strong) DeskodyNotchSong *dragged;
@property NSUInteger place;
@property CGFloat grip;
@property NSPoint dragPoint;
@property(strong) NSTimer *scrollTimer;
// An answer that arrived during a drag.
@property(strong) NSArray *late;
@property BOOL menuOpen;
@end
@implementation DeskodyNotchDrawer
- (BOOL)isFlipped { return YES; }
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.wantsLayer = YES;
    self.hidden = YES;
    _rows = @[];
    _covers = [NSCache new];
    _covers.countLimit = 100;
    _line = [CALayer layer];
    [self.layer addSublayer:_line];
    _messageLabel = dnDrawerLabel(self, NSZeroRect, 11, NSFontWeightRegular, .55);
    _messageLabel.lineBreakMode = NSLineBreakByWordWrapping;
    _messageLabel.maximumNumberOfLines = 2;
    _messageLabel.cell.truncatesLastVisibleLine = YES;
    _scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _scroll.drawsBackground = NO;
    _scroll.hasVerticalScroller = YES;
    _scroll.scrollerStyle = NSScrollerStyleOverlay;
    _scroll.automaticallyAdjustsContentInsets = NO;
    _scroll.documentView = [[DeskodyNotchPage alloc] initWithFrame:NSZeroRect];
    [self addSubview:_scroll];
    [_scroll addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveAlways | NSTrackingInVisibleRect owner:self userInfo:nil]];
    _scroll.contentView.postsBoundsChangedNotifications = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateHover)
        name:NSViewBoundsDidChangeNotification object:_scroll.contentView];
    _words = dnDrawerLabel(_scroll.documentView, NSZeroRect, 13, NSFontWeightMedium, .85);
    _words.lineBreakMode = NSLineBreakByWordWrapping;
    _words.maximumNumberOfLines = 0;
    _sourceLabel = dnDrawerLabel(_scroll.documentView, NSZeroRect, 10, NSFontWeightRegular, .4);
    return self;
}
- (NSString *)text:(NSString *)key { return self.translate ? self.translate(key) : key; }
- (NSString *)message { return self.messageLabel.stringValue; }
- (CGFloat)width { return self.bounds.size.width - dnDrawerMargin * 2; }
- (CGFloat)pageWidth { return [self width] + dnRowInset * 2; }
- (CGFloat)messageHeight {
    return self.message.length ? MIN(30, ceil([self.messageLabel.cell cellSizeForBounds:NSMakeRect(0, 0, [self width], 100)].height)) : 0;
}
- (CGFloat)contentHeight {
    if (self.message.length) return [self messageHeight];
    // Half a row stays visible below the fold as the cue to scroll.
    return self.words.stringValue.length ? MIN(dnWordsHeight, self.scroll.documentView.frame.size.height)
        : MIN(self.rows.count, 4.5) * dnSongHeight;
}
- (CGFloat)desiredHeight { return self.kind ? dnDrawerTop + [self contentHeight] + dnDrawerBottom : 0; }
- (void)layoutContents {
    CGFloat width = [self width];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    self.line.backgroundColor = dnLayerInk(self, dnInk(.1));
    self.line.frame = CGRectMake(dnDrawerMargin, 0, width, .5);
    [CATransaction commit];
    self.messageLabel.hidden = !self.message.length;
    self.messageLabel.frame = NSMakeRect(dnDrawerMargin, dnDrawerTop, width, [self messageHeight]);
    self.scroll.hidden = self.message.length > 0;
    self.scroll.frame = NSMakeRect(dnDrawerMargin - dnRowInset, dnDrawerTop, [self pageWidth], self.message.length ? 0 : [self contentHeight]);
}
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self layoutContents];
}
- (void)viewDidMoveToWindow { [super viewDidMoveToWindow]; if (self.window) [self layoutContents]; }
- (void)viewDidChangeEffectiveAppearance { [super viewDidChangeEffectiveAppearance]; [self layoutContents]; }
- (void)changed {
    [self layoutContents];
    if (self.onResize) self.onResize();
}
- (void)clear {
    [self cancelDrag];
    self.before = nil;
    self.listedSong = nil;
    for (NSView *row in self.rows) [row removeFromSuperview];
    _rows = @[];
    self.words.stringValue = self.sourceLabel.stringValue = self.messageLabel.stringValue = @"";
    [self.scroll.documentView setFrameSize:NSMakeSize([self pageWidth], 0)];
}
- (void)showMessage:(NSString *)message error:(BOOL)error {
    [self clear];
    self.messageLabel.textColor = error ? dnErrorInk() : dnInk(.55);
    self.messageLabel.stringValue = self.messageLabel.toolTip = message;
    [self changed];
}
- (void)open:(NSString *)kind song:(NSString *)song {
    BOOL turned = ![self.kind isEqual:kind];
    if (!turned && [self.song isEqual:song]) return;
    self.kind = kind;
    self.song = song;
    self.hidden = NO;
    // The earlier queue stays until the new one arrives. Words belong to one song only.
    if (turned || ![kind isEqual:@"upcoming"]) {
        _loading = YES;
        [self showMessage:[self text:@"Yükleniyor…"] error:NO];
    }
    [self reload];
}
- (void)reload {
    if (!self.kind) return;
    self.request++;
    if (self.onRequest) self.onRequest(self.request, self.kind);
}
- (void)closeAnimated:(BOOL)animated {
    if (!self.kind) return;
    [self cancelDrag];
    self.request++;
    self.kind = self.song = nil;
    _loading = NO;
    if (self.onResize) self.onResize();
    if (!animated) { [self leave]; return; }
    __weak DeskodyNotchDrawer *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 400 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [weakSelf leave]; });
}
- (void)leave {
    // Opened again meanwhile.
    if (self.kind) return;
    self.hidden = YES;
    [self clear];
    [self layoutContents];
}
- (void)receive:(NSDictionary *)payload {
    if (!self.kind || [payload[@"request"] unsignedIntegerValue] != self.request) return;
    NSString *artwork = dnDrawerText(payload[@"artwork"]);
    if (artwork.length) { [self receiveCover:artwork urls:payload[@"urls"]]; return; }
    // A change on its way is followed by a new reading.
    if (self.editing && [self.kind isEqual:@"upcoming"]) return;
    _loading = NO;
    NSString *error = dnDrawerText(payload[@"error"]);
    if (error.length) { [self showMessage:error error:YES]; return; }
    if ([self.kind isEqual:@"lyrics"]) {
        NSDictionary *lyrics = [payload[@"lyrics"] isKindOfClass:NSDictionary.class] ? payload[@"lyrics"] : @{};
        [self showWords:dnDrawerText(lyrics[@"text"]) source:dnDrawerText(lyrics[@"source"])];
    } else [self showSongs:[payload[@"upcoming"] isKindOfClass:NSArray.class] ? payload[@"upcoming"] : @[]];
}
- (void)showWords:(NSString *)text source:(NSString *)source {
    if (!text.length) { [self showMessage:[self text:@"Bu şarkının sözleri YouTube Music’te yok."] error:NO]; return; }
    [self clear];
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineSpacing = 4;
    self.words.attributedStringValue = [[NSAttributedString alloc] initWithString:text attributes:@{
        NSFontAttributeName:self.words.font, NSForegroundColorAttributeName:self.words.textColor, NSParagraphStyleAttributeName:style}];
    // Clear of the overlay scroller.
    CGFloat width = [self width] - 12;
    CGFloat height = ceil([self.words.cell cellSizeForBounds:NSMakeRect(0, 0, width, CGFLOAT_MAX)].height);
    self.words.frame = NSMakeRect(dnRowInset, 0, width, height);
    self.sourceLabel.stringValue = source;
    self.sourceLabel.frame = NSMakeRect(dnRowInset, height + 10, width, 14);
    [self.scroll.documentView setFrameSize:NSMakeSize([self pageWidth], height + (source.length ? 28 : 4))];
    [self.scroll.documentView scrollPoint:NSZeroPoint];
    [self changed];
}
- (void)showSongs:(NSArray *)songs {
    if (self.dragged) { self.late = songs; return; }
    // The list stays where the user scrolled it while the same song plays.
    NSPoint offset = [self.listedSong isEqual:self.song] ? self.scroll.contentView.bounds.origin : NSZeroPoint;
    NSMutableArray *rows = [NSMutableArray new];
    [self clear];
    for (NSDictionary *song in songs) {
        if (![song isKindOfClass:NSDictionary.class] || !dnDrawerText(song[@"title"]).length) continue;
        [rows addObject:[[DeskodyNotchSong alloc] initWithFrame:NSMakeRect(0, 0, [self pageWidth], dnSongHeight) song:song drawer:self]];
    }
    self.listedSong = self.song;
    [self setRows:rows animated:NO];
    [self applyCovers];
    offset.y = MAX(0, MIN(offset.y, self.scroll.documentView.frame.size.height - self.scroll.contentView.bounds.size.height));
    [self.scroll.documentView scrollPoint:offset];
    [self updateHover];
}
// Shows these rows from top to bottom. Some of them may already be on screen elsewhere.
- (void)setRows:(NSArray<DeskodyNotchSong *> *)rows animated:(BOOL)animated {
    if (!rows.count) {
        NSString *listed = self.listedSong;
        NSArray *before = self.before;
        [self showMessage:[self text:@"Sırada başka şarkı yok."] error:NO];
        self.listedSong = listed;
        self.before = before;
        return;
    }
    self.messageLabel.stringValue = @"";
    for (NSView *row in self.rows) if (![rows containsObject:(DeskodyNotchSong *)row]) [row removeFromSuperview];
    _rows = [rows copy];
    [self.scroll.documentView setFrameSize:NSMakeSize([self pageWidth], rows.count * dnSongHeight)];
    for (NSUInteger i = 0; i < rows.count; i++) {
        if (rows[i].superview != self.scroll.documentView) { [self.scroll.documentView addSubview:rows[i]]; [self slide:rows[i] to:i animated:NO]; }
        else [self slide:rows[i] to:i animated:animated];
        [rows[i] placeAt:i of:rows.count];
    }
    [self changed];
    [self updateHover];
}
- (void)slide:(DeskodyNotchSong *)row to:(NSUInteger)index animated:(BOOL)animated {
    CGFloat y = index * dnSongHeight;
    if (row.frame.origin.y == y) return;
    CGPoint from = ((CALayer *)row.layer.presentationLayer ?: row.layer).position;
    [row setFrameOrigin:NSMakePoint(0, y)];
    if (!animated || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) { [row.layer removeAnimationForKey:@"slide"]; return; }
    CABasicAnimation *slide = [CABasicAnimation animationWithKeyPath:@"position"];
    slide.fromValue = [NSValue valueWithPoint:from];
    slide.duration = .18;
    slide.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [row.layer addAnimation:slide forKey:@"slide"];
}

- (void)mouseEntered:(NSEvent *)event { [self updateHover]; }
- (void)mouseMoved:(NSEvent *)event { [self updateHover]; }
- (void)mouseExited:(NSEvent *)event { [self updateHover]; }
// Rows also pass under a resting pointer while the list scrolls or changes.
- (void)updateHover {
    if (self.holding) return;
    NSPoint point = [self.scroll.documentView convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil];
    BOOL inside = self.window.visible && NSPointInRect(point, self.scroll.documentVisibleRect);
    for (DeskodyNotchSong *row in self.rows) row.pointed = inside && NSPointInRect(point, row.frame);
}
- (BOOL)holding { return self.dragged != nil || self.menuOpen; }
- (void)menuWillOpen:(NSMenu *)menu { self.menuOpen = YES; }
- (void)menuDidClose:(NSMenu *)menu { self.menuOpen = NO; [self released]; }
- (void)released {
    [self updateHover];
    if (self.onRelease) self.onRelease();
}

- (BOOL)send:(NSDictionary *)edit for:(DeskodyNotchSong *)row {
    if (self.editing || !row.entry.length || !self.onEdit) return NO;
    // Set first: sending already updates the notch.
    self.editing = YES;
    self.before = (NSArray<DeskodyNotchSong *> *)self.rows;
    if (self.onEdit(row.entry, edit)) return YES;
    self.editing = NO;
    self.before = nil;
    return NO;
}
- (void)play:(DeskodyNotchSong *)row { [self send:@{@"kind":@"play"} for:row]; }
- (void)remove:(DeskodyNotchSong *)row {
    if (![self send:@{@"kind":@"remove"} for:row]) return;
    NSMutableArray *rows = [self.rows mutableCopy];
    [rows removeObject:row];
    [self setRows:rows animated:YES];
}
- (void)move:(DeskodyNotchSong *)row to:(NSUInteger)index {
    NSMutableArray<DeskodyNotchSong *> *rows = [self.rows mutableCopy];
    NSUInteger from = [rows indexOfObject:row];
    if (from == NSNotFound || index >= rows.count) return;
    if (from != index) {
        [rows removeObjectAtIndex:from];
        [rows insertObject:row atIndex:index];
        // Named by the song above it: numbers would be wrong once the next song starts.
        NSDictionary *edit = index ? @{@"kind":@"move", @"after":rows[index - 1].entry} : @{@"kind":@"move"};
        if (![self send:edit for:row]) rows = [self.rows mutableCopy];
    }
    [self setRows:rows animated:YES];
}
- (void)finishEdit:(BOOL)succeeded {
    if (!self.editing) return;
    self.editing = NO;
    NSArray *before = self.before;
    self.before = nil;
    if (![self.kind isEqual:@"upcoming"]) return;
    if (!succeeded && before.count) [self setRows:before animated:YES];
    [self reload];
}

// Both points are in the window, whose content does not move while the list scrolls.
- (void)drag:(DeskodyNotchSong *)row from:(NSPoint)start to:(NSPoint)point {
    if (!self.dragged) {
        if (self.editing || ![self.rows containsObject:row]) return;
        for (DeskodyNotchSong *other in self.rows) other.pointed = NO;
        self.dragged = row;
        self.place = row.index;
        self.grip = [row convertPoint:start fromView:nil].y;
        row.lifted = YES;
        __weak DeskodyNotchDrawer *weakSelf = self;
        self.scrollTimer = [NSTimer timerWithTimeInterval:1 / 60. repeats:YES block:^(NSTimer *timer) {
            (void)timer;
            [weakSelf scrollAtEdge];
        }];
        [NSRunLoop.mainRunLoop addTimer:self.scrollTimer forMode:NSRunLoopCommonModes];
    }
    if (self.dragged != row) return;
    self.dragPoint = point;
    [self followPointer];
}
- (void)followPointer {
    CGFloat last = (self.rows.count - 1) * dnSongHeight;
    CGFloat y = [self.scroll.documentView convertPoint:self.dragPoint fromView:nil].y - self.grip;
    y = MAX(0, MIN(last, y));
    [self.dragged.layer removeAnimationForKey:@"slide"];
    [self.dragged setFrameOrigin:NSMakePoint(0, y)];
    self.place = (NSUInteger)round(y / dnSongHeight);
    for (DeskodyNotchSong *row in self.rows) {
        if (row == self.dragged) continue;
        // Its place without the dragged song, then with it.
        NSUInteger index = row.index - (row.index > self.dragged.index);
        [self slide:row to:index + (index >= self.place) animated:YES];
    }
}
// Faster the closer the pointer is to the edge, or past it.
- (void)scrollAtEdge {
    NSClipView *clip = self.scroll.contentView;
    CGFloat y = [clip convertPoint:self.dragPoint fromView:nil].y;
    CGFloat above = NSMinY(clip.bounds) + 22 - y, below = y - (NSMaxY(clip.bounds) - 22);
    CGFloat step = above > 0 ? -MIN(above, 44) / 6 : below > 0 ? MIN(below, 44) / 6 : 0;
    CGFloat last = MAX(0, self.scroll.documentView.frame.size.height - clip.bounds.size.height);
    CGFloat offset = MAX(0, MIN(last, clip.bounds.origin.y + step));
    if (offset == clip.bounds.origin.y) return;
    [clip scrollToPoint:NSMakePoint(0, offset)];
    [self.scroll reflectScrolledClipView:clip];
    [self followPointer];
}
- (DeskodyNotchSong *)endDrag {
    DeskodyNotchSong *row = self.dragged;
    [self.scrollTimer invalidate];
    self.scrollTimer = nil;
    self.dragged = nil;
    row.pressed = NO;
    row.lifted = NO;
    return row;
}
- (void)drop {
    if (!self.dragged) return;
    NSUInteger place = self.place;
    NSArray *late = self.late;
    self.late = nil;
    [self move:[self endDrag] to:place];
    // Otherwise the queue is read again anyway.
    if (late && !self.editing) [self showSongs:late];
    [self released];
}
- (void)cancelDrag {
    self.late = nil;
    if (!self.dragged) return;
    [self endDrag];
    for (DeskodyNotchSong *row in self.rows) [self slide:row to:row.index animated:NO];
}
- (void)applyCovers {
    for (DeskodyNotchSong *row in self.rows) {
        NSImage *image = [self.covers objectForKey:row.url];
        if (!image) continue;
        row.cover.imageScaling = NSImageScaleProportionallyUpOrDown;
        row.cover.image = image;
    }
}
- (void)receiveCover:(NSString *)artwork urls:(id)urls {
    if (![urls isKindOfClass:NSArray.class]) return;
    __weak DeskodyNotchDrawer *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSImage *image = dnSquareCover(artwork);
        if (!image) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            for (id url in urls) if ([url isKindOfClass:NSString.class]) [weakSelf.covers setObject:image forKey:url];
            [weakSelf applyCovers];
        });
    });
}
- (void)dealloc {
    [self.scrollTimer invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
@end
