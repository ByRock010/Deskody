#import <QuartzCore/QuartzCore.h>
#import "notch_search.h"

static const CGFloat dnFieldTop = 6, dnFieldHeight = 30, dnMargin = 20;
static const CGFloat dnRowHeight = 36, dnKindsHeight = 28, dnBottom = 10;
static const NSTimeInterval dnSearchDelay = .35;

static NSString *dnSearchText(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
// The kinds of search.rs, "all" first: field name, switch title, name in a mixed list, symbol.
static NSArray<NSArray<NSString *> *> *dnKinds(void) {
    return @[
        @[@"all", @"Tümü", @"", @"music.note"],
        @[@"track", @"Şarkılar", @"Şarkı", @"music.note"],
        @[@"video", @"Videolar", @"Video", @"play.rectangle"],
        @[@"album", @"Albümler", @"Albüm", @"square.stack"],
        @[@"playlist", @"Listeler", @"Liste", @"music.note.list"],
    ];
}
static NSArray<NSString *> *dnKindNamed(NSString *name) {
    for (NSArray *kind in dnKinds()) if ([kind[0] isEqual:name]) return kind;
    return dnKinds()[0];
}
// Finds "Çalış" when "calis" is typed. The Turkish dotless i has no accent to remove.
static NSString *dnFolded(NSString *text) {
    return [[text stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil]
        stringByReplacingOccurrencesOfString:@"ı" withString:@"i"];
}
static NSTextField *dnSearchLabel(NSView *parent, NSRect frame, NSFont *font, NSColor *color) {
    NSTextField *label = [NSTextField labelWithString:@""];
    label.frame = frame;
    label.font = font;
    label.textColor = color;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    [parent addSubview:label];
    return label;
}

@interface DeskodyNotchKind : NSButton
@end
@implementation DeskodyNotchKind
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)acceptsFirstResponder { return NO; }
- (BOOL)needsPanelToBecomeKey { return NO; }
@end

@interface DeskodyNotchResults : NSView
@end
@implementation DeskodyNotchResults
- (BOOL)isFlipped { return YES; }
@end

@interface DeskodyNotchResult : NSButton
@property(copy) NSString *url;
@property(copy) NSDictionary *item;
@property(strong) NSImageView *cover;
// Over the cover while the pointer is on the row.
@property(strong) NSView *playShade;
// At the right edge of a playlist to save to.
@property(strong) NSImageView *mark;
@property(strong) NSButton *star;
@property(strong) NSButton *queue;
@property(strong) NSArray<NSTextField *> *labels;
@property(nonatomic) BOOL favorite;
@property(nonatomic) BOOL queueable;
@property(nonatomic) BOOL queued;
// A playlist to save to has no extra actions, only a mark when it holds the song.
@property(nonatomic) BOOL destination;
@property(nonatomic) BOOL saved;
@property(copy) void (^onHover)(void);
@property(nonatomic) BOOL chosen;
@property(nonatomic) BOOL pointed;
@end
@implementation DeskodyNotchResult
- (instancetype)initWithFrame:(NSRect)frame track:(NSDictionary *)track label:(NSString *)label {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.bordered = NO;
    self.title = @"";
    self.wantsLayer = YES;
    self.layer.cornerRadius = 9;
    _url = [dnSearchText(track[@"url"]) copy];
    NSString *title = dnSearchText(track[@"title"]), *artist = dnSearchText(track[@"artist"]);
    NSMutableArray *details = [NSMutableArray new];
    for (NSString *part in @[label ?: @"", artist, dnSearchText(track[@"detail"])]) if (part.length) [details addObject:part];
    NSString *detail = [details componentsJoinedByString:@" · "];
    NSMutableDictionary *item = [NSMutableDictionary new];
    for (NSString *key in @[@"kind", @"title", @"artist", @"url"]) item[key] = dnSearchText(track[key]);
    _item = [item copy];
    CGFloat height = frame.size.height, text = 44, width = frame.size.width - text - 34;

    _cover = [[NSImageView alloc] initWithFrame:NSMakeRect(8, (height - 28) / 2, 28, 28)];
    _cover.wantsLayer = YES;
    _cover.layer.cornerRadius = 5;
    _cover.layer.masksToBounds = YES;
    _cover.contentTintColor = dnInk(.4);
    // YouTube Music's list of liked songs has no cover of its own.
    _cover.image = [NSImage imageWithSystemSymbolName:[_url hasSuffix:@"/playlist?list=LM"] ? @"heart.fill" : dnKindNamed(track[@"kind"])[3]
        accessibilityDescription:nil];
    [self addSubview:_cover];
    // NSButton is flipped: the title comes first.
    NSTextField *titleLabel = dnSearchLabel(self, NSMakeRect(text, detail.length ? 2 : 9, width, 17),
        [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium], dnInk(1));
    titleLabel.stringValue = title;
    NSTextField *detailLabel = dnSearchLabel(self, NSMakeRect(text, 19, width, 14), [NSFont systemFontOfSize:10.5], dnInk(.5));
    detailLabel.stringValue = detail;
    _labels = @[titleLabel, detailLabel];
    _playShade = [[NSView alloc] initWithFrame:_cover.frame];
    _playShade.wantsLayer = YES;
    _playShade.layer.cornerRadius = _cover.layer.cornerRadius;
    _playShade.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:.6].CGColor;
    _playShade.hidden = YES;
    NSImageView *play = [[NSImageView alloc] initWithFrame:NSInsetRect(_playShade.bounds, 7, 7)];
    play.image = [NSImage imageWithSystemSymbolName:@"play.fill" accessibilityDescription:nil];
    play.contentTintColor = NSColor.whiteColor;
    [_playShade addSubview:play];
    [self addSubview:_playShade];
    _mark = [[NSImageView alloc] initWithFrame:NSMakeRect(frame.size.width - 27, (height - 14) / 2, 14, 14)];
    _mark.contentTintColor = dnInk(.85);
    _mark.hidden = YES;
    [self addSubview:_mark];
    NSMutableArray *accessories = [NSMutableArray new];
    for (NSUInteger i = 0; i < 2; i++) {
        DeskodyNotchKind *button = [[DeskodyNotchKind alloc] initWithFrame:NSMakeRect(frame.size.width - 33 - i * 27, (height - 26) / 2, 26, 26)];
        button.bordered = NO;
        button.title = @"";
        button.imagePosition = NSImageOnly;
        button.contentTintColor = dnInk(.75);
        button.hidden = YES;
        [self addSubview:button];
        [accessories addObject:button];
    }
    _queue = accessories[0];
    _star = accessories[1];
    [self setAccessibilityLabel:detail.length ? [NSString stringWithFormat:@"%@, %@", title, detail] : title];
    self.toolTip = self.accessibilityLabel;
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveAlways | NSTrackingInVisibleRect
        owner:self userInfo:nil]];
    return self;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)acceptsFirstResponder { return NO; }
- (BOOL)needsPanelToBecomeKey { return NO; }
- (NSView *)hitTest:(NSPoint)point {
    NSView *hit = [super hitTest:point];
    return !hit || [hit isKindOfClass:DeskodyNotchKind.class] ? hit : self;
}
// Movement only: rows also pass under a resting pointer while the arrow keys scroll.
- (void)mouseMoved:(NSEvent *)event { self.pointed = YES; if (self.onHover) self.onHover(); }
- (void)mouseEntered:(NSEvent *)event {}
- (void)mouseExited:(NSEvent *)event { self.pointed = NO; }
- (void)setChosen:(BOOL)chosen {
    _chosen = chosen;
    [self applyInk];
    [self setAccessibilitySelected:chosen];
    [self updateAccessories];
}
- (void)applyInk {
    self.cover.layer.backgroundColor = dnLayerInk(self, dnInk(.08));
    self.layer.backgroundColor = dnLayerInk(self, dnInk(self.chosen ? .11 : 0));
}
- (void)viewDidMoveToWindow { [super viewDidMoveToWindow]; if (self.window) [self applyInk]; }
- (void)viewDidChangeEffectiveAppearance { [super viewDidChangeEffectiveAppearance]; [self applyInk]; }
- (void)setPointed:(BOOL)pointed { _pointed = pointed; [self updateAccessories]; }
- (void)setFavorite:(BOOL)favorite { _favorite = favorite; [self updateAccessories]; }
- (void)setQueueable:(BOOL)queueable { _queueable = queueable; [self updateAccessories]; }
- (void)setQueued:(BOOL)queued { _queued = queued; [self updateAccessories]; }
// Every row that can be queued says so. The star appears on the current row; a favourite keeps it.
- (void)updateAccessories {
    if (self.destination) {
        self.mark.hidden = !self.chosen && !self.saved;
        self.mark.image = [NSImage imageWithSystemSymbolName:self.saved ? @"checkmark" : @"plus" accessibilityDescription:nil];
        return;
    }
    // The arrow keys move on from the row under a resting pointer.
    self.playShade.hidden = !self.pointed || !self.chosen;
    self.star.image = [NSImage imageWithSystemSymbolName:self.favorite ? @"star.fill" : @"star" accessibilityDescription:nil];
    self.queue.image = [NSImage imageWithSystemSymbolName:self.queued ? @"checkmark" : @"text.badge.plus" accessibilityDescription:nil];
    self.star.hidden = !self.chosen && !self.favorite;
    self.queue.hidden = !self.queueable;
    self.queue.contentTintColor = dnInk(self.chosen || self.queued ? .75 : .4);
    CGFloat right = !self.star.hidden ? 65 : self.queueable ? 38 : 12;
    for (NSTextField *label in self.labels) {
        NSRect frame = label.frame;
        frame.size.width = self.bounds.size.width - frame.origin.x - right;
        label.frame = frame;
    }
}
@end

@interface DeskodyNotchSearch ()
@property(strong) NSView *fieldBackground;
@property(strong) NSImageView *icon;
@property(strong) NSProgressIndicator *spinner;
@property(strong) NSTextField *messageLabel;
@property(strong) NSScrollView *scroll;
@property(strong) NSMutableDictionary<NSString *, id> *covers;
@property(strong) NSTimer *delay;
@property(copy) NSString *query;
@property(copy) NSString *source;
@property(copy) NSString *kind;
@property(copy) NSString *list;
@property(strong) NSCache<NSString *, NSImage *> *recentCovers;
@property(copy) NSString *queueing;
// Set while choosing a playlist for this song; the playlists arrive later.
@property(copy) NSString *song;
@property(copy) NSArray<NSDictionary *> *playlists;
@property(readwrite) BOOL browsing;
// The library read last, and whose it is. It is shown at once the next time.
@property(copy) NSArray<NSDictionary *> *collection;
@property(copy) NSString *collectionSource;
@property NSUInteger request;
@property BOOL searchable;
@property BOOL pending;
@property BOOL failed;
@end

@implementation DeskodyNotchSearch
- (BOOL)isFlipped { return YES; }
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.wantsLayer = YES;
    _query = @"";
    _kind = @"all";
    _rows = @[];
    _selected = -1;
    _covers = [NSMutableDictionary new];
    _list = @"recents";
    // Only while Deskody runs: the saved lists hold no covers.
    _recentCovers = [NSCache new];
    _recentCovers.countLimit = 160;

    _fieldBackground = [[DeskodyNotchResults alloc] initWithFrame:NSZeroRect];
    _fieldBackground.wantsLayer = YES;
    _fieldBackground.layer.cornerRadius = 10;
    [self addSubview:_fieldBackground];
    _icon = [[NSImageView alloc] initWithFrame:NSMakeRect(9, 8, 14, 14)];
    _icon.image = [NSImage imageWithSystemSymbolName:@"magnifyingglass" accessibilityDescription:nil];
    _icon.contentTintColor = dnInk(.5);
    [_fieldBackground addSubview:_icon];
    _spinner = [[NSProgressIndicator alloc] initWithFrame:_icon.frame];
    _spinner.style = NSProgressIndicatorStyleSpinning;
    _spinner.controlSize = NSControlSizeSmall;
    _spinner.displayedWhenStopped = NO;
    [_fieldBackground addSubview:_spinner];

    _field = [NSTextField textFieldWithString:@""];
    _field.bordered = NO;
    _field.drawsBackground = NO;
    _field.focusRingType = NSFocusRingTypeNone;
    _field.font = [NSFont systemFontOfSize:13];
    _field.textColor = dnInk(1);
    _field.cell.scrollable = YES;
    _field.cell.wraps = NO;
    _field.delegate = self;
    [_fieldBackground addSubview:_field];

    NSMutableArray *kinds = [NSMutableArray new];
    for (NSArray *kind in dnKinds()) {
        DeskodyNotchKind *button = [[DeskodyNotchKind alloc] initWithFrame:NSZeroRect];
        button.bordered = NO;
        button.wantsLayer = YES;
        button.layer.cornerRadius = 7;
        button.identifier = kind[0];
        button.target = self;
        button.action = @selector(kindPressed:);
        [button setAccessibilityRole:NSAccessibilityRadioButtonRole];
        [self addSubview:button];
        [kinds addObject:button];
    }
    _kinds = kinds;
    NSMutableArray *lists = [NSMutableArray new];
    for (NSString *name in @[@"recents", @"favorites", @"clear"]) {
        DeskodyNotchKind *button = [[DeskodyNotchKind alloc] initWithFrame:NSZeroRect];
        button.bordered = NO;
        button.wantsLayer = YES;
        button.layer.cornerRadius = 7;
        button.identifier = name;
        button.target = self;
        button.hidden = YES;
        BOOL clears = [name isEqual:@"clear"];
        button.action = clears ? @selector(clearPressed:) : @selector(listPressed:);
        [self addSubview:button];
        if (clears) _clear = button;
        else {
            [button setAccessibilityRole:NSAccessibilityRadioButtonRole];
            [lists addObject:button];
        }
    }
    _lists = lists;

    _messageLabel = dnSearchLabel(self, NSZeroRect, [NSFont systemFontOfSize:11], dnInk(.55));
    _messageLabel.lineBreakMode = NSLineBreakByWordWrapping;
    _messageLabel.maximumNumberOfLines = 2;
    _messageLabel.cell.truncatesLastVisibleLine = YES;
    _scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _scroll.drawsBackground = NO;
    _scroll.hasVerticalScroller = YES;
    _scroll.scrollerStyle = NSScrollerStyleOverlay;
    _scroll.verticalScrollElasticity = NSScrollElasticityAllowed;
    _scroll.automaticallyAdjustsContentInsets = NO;
    _scroll.documentView = [[DeskodyNotchResults alloc] initWithFrame:NSZeroRect];
    [self addSubview:_scroll];
    return self;
}
- (void)applyInk {
    self.fieldBackground.layer.backgroundColor = dnLayerInk(self, dnInk(.09));
    if (self.source) [self updateKinds];
}
- (void)viewDidMoveToWindow { [super viewDidMoveToWindow]; if (self.window) [self applyInk]; }
- (void)viewDidChangeEffectiveAppearance { [super viewDidChangeEffectiveAppearance]; [self applyInk]; }
- (NSView *)hitTest:(NSPoint)point { return self.active ? [super hitTest:point] : nil; }
- (NSString *)text:(NSString *)key { return self.translate ? self.translate(key) : key; }
- (NSString *)message { return self.messageLabel.stringValue; }
- (BOOL)loading { return self.active && self.pending && !self.rows.count && !self.message.length; }
- (NSArray *)itemsIn:(NSString *)list {
    id items = self.library[list];
    return [items isKindOfClass:NSArray.class] ? items : @[];
}
// Spotify's search returns no videos. The library offers the kinds it holds, if there is a choice.
- (BOOL)offersKind:(NSString *)kind {
    if (!self.browsing) return self.searchable && !([kind isEqual:@"video"] && [self.source isEqual:@"Spotify"]);
    NSSet *kinds = [NSSet setWithArray:[self.collection valueForKey:@"kind"] ?: @[]];
    return kinds.count > 1 && ([kind isEqual:@"all"] || [kinds containsObject:kind]);
}
// Without a query and without earlier music, the search stays a single field.
- (CGFloat)kindsHeight {
    if (self.song) return 0;
    if (self.browsing) return [self offersKind:@"all"] ? dnKindsHeight : 0;
    return self.searchable || [self itemsIn:@"recents"].count || [self itemsIn:@"favorites"].count ? dnKindsHeight : 0;
}

- (CGFloat)resultsHeight {
    // Half a row stays visible below the fold as the cue to scroll.
    CGFloat limit = self.message.length ? 3.5 : 4.5;
    return MIN(self.rows.count, limit) * dnRowHeight;
}
- (CGFloat)messageHeight {
    if (!self.message.length) return 0;
    CGFloat width = self.bounds.size.width - dnMargin * 2 - 18;
    return 11 + MIN(30, ceil([self.messageLabel.cell cellSizeForBounds:NSMakeRect(0, 0, width, 100)].height));
}
- (CGFloat)desiredHeight {
    return dnFieldTop + dnFieldHeight + [self kindsHeight] + [self messageHeight]
        + (self.rows.count ? 6 + [self resultsHeight] : 0) + dnBottom;
}
- (void)layoutContents {
    CGFloat width = self.bounds.size.width - dnMargin * 2;
    self.fieldBackground.frame = NSMakeRect(dnMargin, dnFieldTop, width, dnFieldHeight);
    self.field.frame = NSMakeRect(29, 7, MAX(0, width - 38), 17);
    CGFloat y = dnFieldTop + dnFieldHeight, x = dnMargin;
    // The kinds move closer together where the longest titles would not fit.
    CGFloat titles = 0, padding = 18;
    NSUInteger offered = 0;
    for (NSButton *button in self.kinds) {
        button.hidden = ![self offersKind:button.identifier];
        if (!button.hidden) { titles += ceil(button.attributedTitle.size.width) + 2; offered++; }
    }
    if (offered) padding = MAX(8, MIN(padding, floor((width + 2 - titles) / offered)));
    for (NSButton *button in self.kinds) {
        if (button.hidden) continue;
        CGFloat size = ceil(button.attributedTitle.size.width) + padding;
        button.frame = NSMakeRect(x, y + 7, size, dnKindsHeight - 7);
        x += size + 2;
    }
    for (NSButton *button in self.lists) {
        button.hidden = self.song || self.browsing || self.searchable || ![self itemsIn:button.identifier].count;
        if (button.hidden) continue;
        CGFloat size = ceil(button.attributedTitle.size.width) + 18;
        button.frame = NSMakeRect(x, y + 7, size, dnKindsHeight - 7);
        x += size + 2;
    }
    self.clear.hidden = self.lists[0].hidden || ![self.list isEqual:@"recents"];
    CGFloat clearSize = ceil(self.clear.attributedTitle.size.width) + 18;
    self.clear.frame = NSMakeRect(dnMargin + width - clearSize, y + 7, clearSize, dnKindsHeight - 7);
    y += [self kindsHeight];
    self.messageLabel.hidden = !self.message.length;
    if (self.message.length) {
        self.messageLabel.frame = NSMakeRect(dnMargin + 9, y + 8, width - 18, [self messageHeight] - 11);
        y += [self messageHeight];
    }
    self.scroll.hidden = !self.rows.count;
    self.scroll.frame = NSMakeRect(dnMargin, y + 6, width, [self resultsHeight]);
}
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self layoutContents];
}
- (void)changed {
    [self layoutContents];
    if (self.onResize) self.onResize();
}
- (void)titleSwitch:(NSButton *)button title:(NSString *)title on:(BOOL)on {
    button.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName:[NSFont systemFontOfSize:11 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName:dnInk(on ? 1 : .5),
    }];
    button.layer.backgroundColor = dnLayerInk(self, dnInk(on ? .14 : 0));
    [button setAccessibilityLabel:title];
    if (button != self.clear) [button setAccessibilityValue:on ? @1 : @0];
}
- (void)updateKinds {
    for (NSButton *button in self.kinds)
        [self titleSwitch:button title:[self text:dnKindNamed(button.identifier)[1]] on:[button.identifier isEqual:self.kind]];
    for (NSButton *button in self.lists)
        [self titleSwitch:button title:[self text:[button.identifier isEqual:@"recents"] ? @"Son çalınanlar" : @"Favoriler"]
            on:[button.identifier isEqual:self.list]];
    [self titleSwitch:self.clear title:[self text:@"Temizle"] on:NO];
    self.clear.toolTip = [self text:@"Son çalınanları temizle"];
    [self.clear setAccessibilityLabel:self.clear.toolTip];
    NSString *placeholder = [[self text:self.song ? @"“{}” için liste seç…" : self.browsing ? @"{} kitaplığında bul…" : @"{} içinde ara…"]
        stringByReplacingOccurrencesOfString:@"{}" withString:self.song ?: self.source ?: @""];
    self.field.placeholderAttributedString = [[NSAttributedString alloc] initWithString:placeholder attributes:@{
        NSFontAttributeName:self.field.font, NSForegroundColorAttributeName:dnInk(.4),
    }];
    [self.field setAccessibilityLabel:placeholder];
}
- (void)updateProgress {
    BOOL working = self.pending || self.busy;
    self.icon.hidden = working;
    if (working) [self.spinner startAnimation:nil]; else [self.spinner stopAnimation:nil];
    self.scroll.alphaValue = working ? .55 : 1;
}
- (void)setBusy:(BOOL)busy {
    if (_busy == busy) return;
    _busy = busy;
    [self updateProgress];
}
- (void)setActive:(BOOL)active {
    _active = active;
    if (!active) {
        // Late results belong to a search that is no longer on screen.
        [self.delay invalidate];
        self.delay = nil;
        self.request++;
        self.pending = NO;
        [self updateProgress];
    }
}
- (void)resetForSource:(NSString *)source { [self resetForSource:source song:nil]; }
- (void)resetForCollectionOf:(NSString *)source {
    self.browsing = YES;
    self.source = source;
    self.song = nil;
    self.playlists = nil;
    self.kind = @"all";
    self.field.stringValue = @"";
    self.queueing = nil;
    self.failed = self.searchable = NO;
    [self.delay invalidate];
    self.delay = nil;
    if (![source isEqual:self.collectionSource]) self.collection = nil;
    [self updateKinds];
    [self filterCollection];
    [self requestCollection];
}
// The library shown last stays usable while it is read again.
- (void)requestCollection {
    self.request++;
    self.failed = NO;
    self.pending = !self.collection;
    [self updateProgress];
    if (self.onCollection) self.onCollection(self.request);
}
- (void)filterCollection {
    NSString *filter = dnFolded([self.field.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]);
    NSMutableArray *items = [NSMutableArray new];
    for (NSDictionary *item in self.collection) {
        if (![self.kind isEqual:@"all"] && ![item[@"kind"] isEqual:self.kind]) continue;
        if (filter.length && ![dnFolded(dnSearchText(item[@"title"])) containsString:filter]
            && ![dnFolded(dnSearchText(item[@"artist"])) containsString:filter]) continue;
        [items addObject:item];
    }
    [self showTracks:items];
    self.messageLabel.textColor = dnInk(.55);
    self.messageLabel.stringValue = self.rows.count || !self.collection ? @""
        : self.collection.count ? [self text:@"Kitaplığında bu adla bir şey yok."]
        : [[self text:@"{} kitaplığında liste veya albüm yok."] stringByReplacingOccurrencesOfString:@"{}" withString:self.source ?: @""];
    [self changed];
}
- (void)receiveCollection:(NSArray *)collection {
    NSMutableArray *items = [NSMutableArray new];
    for (id item in collection) if ([item isKindOfClass:NSDictionary.class]) [items addObject:item];
    if ([items isEqual:self.collection]) return;
    CGPoint scrolled = self.scroll.contentView.bounds.origin;
    NSString *chosen = self.selected >= 0 ? ((DeskodyNotchResult *)self.rows[(NSUInteger)self.selected]).url : nil;
    self.collection = items;
    self.collectionSource = self.source;
    if (![self offersKind:self.kind]) self.kind = @"all";
    [self updateKinds];
    [self filterCollection];
    // The user may already have moved through the previous list.
    for (NSUInteger i = 0; i < self.rows.count; i++)
        if ([((DeskodyNotchResult *)self.rows[i]).url isEqual:chosen]) [self selectRow:(NSInteger)i scroll:NO];
    [self.scroll.documentView scrollPoint:scrolled];
}
- (void)resetForSource:(NSString *)source song:(NSString *)song {
    self.browsing = NO;
    self.source = source;
    self.song = song;
    self.playlists = nil;
    self.kind = @"all";
    self.field.stringValue = @"";
    self.queueing = nil;
    self.list = [self itemsIn:@"recents"].count || ![self itemsIn:@"favorites"].count ? @"recents" : @"favorites";
    [self updateKinds];
    [self searchNow:NO];
    if (!song) return;
    self.request++;
    self.pending = YES;
    [self updateProgress];
    if (self.onPlaylists) self.onPlaylists(self.request);
}
// The playlists whose name contains the text of the field.
- (void)filterPlaylists {
    NSString *filter = dnFolded([self.field.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]);
    NSMutableArray *items = [NSMutableArray new];
    NSMutableSet *saved = [NSMutableSet new];
    for (NSDictionary *playlist in self.playlists) {
        if (![playlist isKindOfClass:NSDictionary.class]) continue;
        NSString *title = dnSearchText(playlist[@"title"]), *identifier = dnSearchText(playlist[@"id"]);
        if (filter.length && ![dnFolded(title) containsString:filter]) continue;
        BOOL holds = [playlist[@"saved"] isEqual:@YES];
        if (holds) [saved addObject:identifier];
        [items addObject:@{@"kind":@"playlist", @"title":title, @"url":identifier,
            @"artist":holds ? [self text:@"Şarkı bu listede"] : @""}];
    }
    self.failed = self.searchable = NO;
    [self showTracks:items];
    for (DeskodyNotchResult *row in self.rows) row.saved = [saved containsObject:row.url];
    // Start at the first playlist that does not have the song yet.
    for (NSUInteger i = 0; i < self.rows.count; i++) if (!((DeskodyNotchResult *)self.rows[i]).saved) {
        [self selectRow:(NSInteger)i scroll:NO];
        break;
    }
    self.messageLabel.textColor = dnInk(.55);
    self.messageLabel.stringValue = self.rows.count || !self.playlists ? @""
        : self.playlists.count ? [self text:@"Bu adla bir listen yok."]
        : [[self text:@"{} hesabında şarkı ekleyebileceğin bir liste yok."] stringByReplacingOccurrencesOfString:@"{}" withString:self.source ?: @""];
    [self changed];
}
- (void)setLibrary:(NSDictionary *)library {
    library = [library isKindOfClass:NSDictionary.class] ? library : @{};
    if ([library isEqual:_library]) return;
    _library = [library copy];
    if (!self.source || self.song) return;
    if (self.searchable || self.browsing) [self updateRows];
    else {
        // The other list takes over when this one was just emptied.
        NSString *other = [self.list isEqual:@"recents"] ? @"favorites" : @"recents";
        if (![self itemsIn:self.list].count && [self itemsIn:other].count) self.list = other;
        [self updateKinds];
        [self showList];
    }
}
- (void)setCanQueue:(BOOL)canQueue {
    if (_canQueue == canQueue) return;
    _canQueue = canQueue;
    [self updateRows];
}
- (void)updateRows {
    NSSet *favorites = [NSSet setWithArray:[[self itemsIn:@"favorites"] valueForKey:@"url"] ?: @[]];
    if (self.song) return;
    for (DeskodyNotchResult *row in self.rows) {
        row.favorite = [favorites containsObject:row.url];
        // Spotify only queues single songs.
        row.queueable = self.canQueue && (![self.source isEqual:@"Spotify"] || [row.item[@"kind"] isEqual:@"track"]);
        row.star.toolTip = [self text:row.favorite ? @"Favorilerden çıkar" : @"Favorilere ekle"];
        row.queue.toolTip = [[self text:@"Sıraya ekle"] stringByAppendingString:@" (⇧↩)"];
        [row.star setAccessibilityLabel:row.star.toolTip];
        [row.queue setAccessibilityLabel:[self text:@"Sıraya ekle"]];
        NSMutableArray *actions = [NSMutableArray new];
        __weak DeskodyNotchSearch *weakSelf = self;
        __weak DeskodyNotchResult *weakRow = row;
        if (row.queueable) [actions addObject:[[NSAccessibilityCustomAction alloc] initWithName:row.queue.accessibilityLabel
            handler:^BOOL { [weakSelf queueRow:weakRow]; return YES; }]];
        [actions addObject:[[NSAccessibilityCustomAction alloc] initWithName:row.star.toolTip
            handler:^BOOL { [weakSelf starPressed:weakRow.star]; return YES; }]];
        row.accessibilityCustomActions = actions;
    }
}
// The music picked before, in place of results.
- (void)showList {
    self.messageLabel.stringValue = @"";
    CGPoint scrolled = self.scroll.contentView.bounds.origin;
    NSInteger selected = self.selected;
    [self showTracks:[self itemsIn:self.list]];
    if (selected > 0 && selected < (NSInteger)self.rows.count) [self selectRow:selected scroll:NO];
    [self changed];
    [self.scroll.documentView scrollPoint:scrolled];
}

- (void)selectRow:(NSInteger)index scroll:(BOOL)scroll {
    _selected = index;
    for (NSUInteger i = 0; i < self.rows.count; i++) ((DeskodyNotchResult *)self.rows[i]).chosen = (NSInteger)i == index;
    if (scroll && index >= 0) [self.rows[(NSUInteger)index] scrollRectToVisible:self.rows[(NSUInteger)index].bounds];
}
- (void)showTracks:(NSArray *)tracks {
    for (NSView *row in self.rows) [row removeFromSuperview];
    NSMutableArray *rows = [NSMutableArray new];
    NSView *document = self.scroll.documentView;
    CGFloat width = self.bounds.size.width - dnMargin * 2;
    __weak DeskodyNotchSearch *weakSelf = self;
    for (NSDictionary *track in tracks) {
        if (![track isKindOfClass:NSDictionary.class] || !dnSearchText(track[@"url"]).length) continue;
        NSInteger index = (NSInteger)rows.count;
        DeskodyNotchResult *row = [[DeskodyNotchResult alloc]
            initWithFrame:NSMakeRect(0, index * dnRowHeight, width, dnRowHeight) track:track
            // Only a mixed list needs to say what each result is.
            label:self.song ? @"" : (!self.searchable && !self.browsing) || [self.kind isEqual:@"all"] ? [self text:dnKindNamed(track[@"kind"])[2]] : @""];
        row.destination = self.song != nil;
        row.target = self;
        row.action = @selector(rowPressed:);
        row.onHover = ^{
            if (weakSelf.selected != index) [weakSelf selectRow:index scroll:NO];
        };
        row.star.target = row.queue.target = self;
        row.star.action = @selector(starPressed:);
        row.queue.action = @selector(queuePressed:);
        [document addSubview:row];
        [rows addObject:row];
    }
    _rows = rows;
    [document setFrameSize:NSMakeSize(width, rows.count * dnRowHeight)];
    [document scrollPoint:NSZeroPoint];
    [self updateRows];
    [self selectRow:rows.count ? 0 : -1 scroll:NO];
    [self applyCovers];
}
- (void)applyCovers {
    for (DeskodyNotchResult *row in self.rows) {
        NSImage *image = self.covers[row.url] ?: [self.recentCovers objectForKey:row.url];
        if (!image || row.cover.image == image) continue;
        row.cover.imageScaling = NSImageScaleProportionallyUpOrDown;
        row.cover.image = image;
    }
}

// Starts a new request for the field's text, or clears the results when it is too short.
- (void)searchNow:(BOOL)now {
    if (self.song) { [self filterPlaylists]; return; }
    if (self.browsing) { [self filterCollection]; return; }
    [self.delay invalidate];
    self.delay = nil;
    self.request++;
    self.failed = NO;
    self.query = [self.field.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    __block NSUInteger characters = 0;
    [self.query enumerateSubstringsInRange:NSMakeRange(0, self.query.length) options:NSStringEnumerationByComposedCharacterSequences
        usingBlock:^(NSString *substring, NSRange range, NSRange enclosing, BOOL *stop) {
            (void)substring; (void)range; (void)enclosing; (void)stop;
            characters++;
        }];
    self.searchable = self.pending = characters >= 2;
    self.messageLabel.stringValue = @"";
    if (!self.pending) {
        [self.covers removeAllObjects];
        [self showTracks:[self itemsIn:self.list]];
    }
    [self updateProgress];
    // Earlier results stay, dimmed, until the next ones arrive: no resizing per keystroke.
    [self changed];
    if (!self.pending) return;
    if (now) { [self sendRequest]; return; }
    __weak DeskodyNotchSearch *weakSelf = self;
    self.delay = [NSTimer timerWithTimeInterval:dnSearchDelay repeats:NO block:^(NSTimer *timer) {
        (void)timer;
        [weakSelf sendRequest];
    }];
    [NSRunLoop.mainRunLoop addTimer:self.delay forMode:NSRunLoopCommonModes];
}
- (void)sendRequest {
    [self.delay invalidate];
    self.delay = nil;
    [self.covers removeAllObjects];
    if (self.onSearch) self.onSearch(self.request, self.kind, self.query);
}
- (void)receive:(NSDictionary *)payload {
    if (!self.active || [payload[@"request"] unsignedIntegerValue] != self.request) return;
    NSString *artwork = dnSearchText(payload[@"artwork"]);
    if (artwork.length) { [self receiveCover:artwork urls:payload[@"urls"]]; return; }
    self.pending = NO;
    [self updateProgress];
    NSString *error = dnSearchText(payload[@"error"]);
    if (self.song) {
        if (error.length) { [self showError:error]; return; }
        self.playlists = [payload[@"playlists"] isKindOfClass:NSArray.class] ? payload[@"playlists"] : @[];
        [self filterPlaylists];
        return;
    }
    if (self.browsing) {
        self.failed = error.length > 0;
        if (error.length) [self showError:error];
        else [self receiveCollection:[payload[@"collection"] isKindOfClass:NSArray.class] ? payload[@"collection"] : @[]];
        return;
    }
    NSArray *tracks = [payload[@"tracks"] isKindOfClass:NSArray.class] ? payload[@"tracks"] : @[];
    [self showTracks:error.length ? @[] : tracks];
    if (error.length) { [self showError:error]; self.failed = YES; return; }
    self.messageLabel.textColor = dnInk(.55);
    self.messageLabel.stringValue = self.rows.count ? @""
        : [self text:@"Sonuç bulunamadı. Farklı bir ad dene."];
    [self changed];
}
- (void)receiveCover:(NSString *)artwork urls:(id)urls {
    if (![urls isKindOfClass:NSArray.class]) return;
    NSUInteger request = self.request;
    __weak DeskodyNotchSearch *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSImage *image = dnSquareCover(artwork);
        if (!image) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            DeskodyNotchSearch *view = weakSelf;
            if (view.request != request) return;
            // Covers can overtake their results.
            for (id url in urls) if ([url isKindOfClass:NSString.class]) {
                view.covers[url] = image;
                [view.recentCovers setObject:image forKey:url];
            }
            if (!view.pending) [view applyCovers];
        });
    });
}
- (void)showError:(NSString *)error {
    self.messageLabel.textColor = dnErrorInk();
    self.messageLabel.stringValue = error;
    self.messageLabel.toolTip = error;
    [self changed];
    NSAccessibilityPostNotificationWithUserInfo(self.window ?: self, NSAccessibilityAnnouncementRequestedNotification,
        @{NSAccessibilityAnnouncementKey: error, NSAccessibilityPriorityKey: @(NSAccessibilityPriorityMedium)});
}

- (void)rowPressed:(DeskodyNotchResult *)row {
    if (self.busy || !self.onPlay) return;
    [self selectRow:(NSInteger)[self.rows indexOfObject:row] scroll:NO];
    if (self.song) {
        if (row.saved) [self showError:[self text:@"Bu şarkı zaten bu listede."]];
        else if (self.onSave) self.onSave(@{@"id":row.url, @"title":row.item[@"title"]});
        return;
    }
    self.onPlay(row.item);
}
- (void)queueRow:(DeskodyNotchResult *)row {
    if (self.busy || self.queueing || !row.queueable || !self.onQueue) return;
    if (!self.onQueue(row.item)) return;
    self.queueing = row.url;
    row.queue.alphaValue = .4;
}
- (void)queuePressed:(NSButton *)button { [self queueRow:(DeskodyNotchResult *)button.superview]; }
- (void)starPressed:(NSButton *)button {
    DeskodyNotchResult *row = (DeskodyNotchResult *)button.superview;
    if (!self.busy && !self.queueing && row && self.onFavorite) self.onFavorite(row.item, !row.favorite);
}
- (void)clearPressed:(NSButton *)button { if (!self.busy && !self.queueing && self.onClearRecents) self.onClearRecents(); }
- (void)listPressed:(NSButton *)button { [self chooseList:button.identifier]; }
- (void)chooseList:(NSString *)list {
    if ([list isEqual:self.list]) return;
    self.list = list;
    [self updateKinds];
    [self showList];
}
- (void)finishCommand:(NSString *)error {
    NSString *url = self.queueing;
    self.queueing = nil;
    for (DeskodyNotchResult *row in self.rows) {
        row.queue.alphaValue = 1;
        if (url && [row.url isEqual:url]) row.queued = !error;
    }
    if (error) [self showError:error];
    else if (url) NSAccessibilityPostNotificationWithUserInfo(self.window ?: self, NSAccessibilityAnnouncementRequestedNotification,
        @{NSAccessibilityAnnouncementKey: [self text:@"Sıraya eklendi"], NSAccessibilityPriorityKey: @(NSAccessibilityPriorityMedium)});
}
- (void)chooseKind:(NSString *)kind {
    if ([kind isEqual:self.kind]) return;
    self.kind = kind;
    [self updateKinds];
    [self searchNow:YES];
}
- (void)kindPressed:(NSButton *)button { [self chooseKind:button.identifier]; }
- (void)controlTextDidChange:(NSNotification *)notification { [self searchNow:NO]; }
- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)command {
    NSInteger count = (NSInteger)self.rows.count;
    if (command == @selector(moveDown:) || command == @selector(moveUp:)) {
        if (count) [self selectRow:(self.selected + (command == @selector(moveDown:) ? 1 : count - 1)) % count scroll:YES];
    } else if (command == @selector(insertNewlineIgnoringFieldEditor:)
        || (command == @selector(insertNewline:) && NSApp.currentEvent.type == NSEventTypeKeyDown
            && NSApp.currentEvent.modifierFlags & NSEventModifierFlagShift)) {
        // Shift or Option with Return adds the result after the current track.
        if (!self.delay && !self.failed && !self.pending && self.selected >= 0)
            [self queueRow:(DeskodyNotchResult *)self.rows[(NSUInteger)self.selected]];
    } else if (command == @selector(insertNewline:)) {
        // Never start a result that belongs to an earlier query.
        if (self.browsing && self.failed && !self.rows.count) [self requestCollection];
        else if (!self.song && !self.browsing && (self.delay || self.failed)) [self searchNow:YES];
        else if (!self.pending && self.selected >= 0) [self rowPressed:(DeskodyNotchResult *)self.rows[(NSUInteger)self.selected]];
    } else if (command == @selector(insertTab:) || command == @selector(insertBacktab:)) {
        NSMutableArray *names = [NSMutableArray new];
        BOOL kinds = self.searchable || self.browsing;
        for (NSButton *button in kinds ? self.kinds : self.lists) if (!button.hidden) [names addObject:button.identifier];
        NSUInteger step = command == @selector(insertTab:) ? 1 : names.count - 1;
        if (!names.count) return YES;
        NSString *next = names[([names indexOfObject:kinds ? self.kind : self.list] + step) % names.count];
        if (kinds) [self chooseKind:next]; else [self chooseList:next];
    } else if (command == @selector(cancelOperation:)) {
        if (self.field.stringValue.length) { self.field.stringValue = @""; [self searchNow:NO]; }
        else if (self.onClose) self.onClose();
    } else return NO;
    return YES;
}
@end
