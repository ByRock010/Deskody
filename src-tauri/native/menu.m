#import <Cocoa/Cocoa.h>
#import "menu.h"
#import "rules.h"
#import "status_panel.h"
#import "notch_search.h"
#import "notch_drawer.h"
#import "notch_suggestions.h"

static NSLock *stateLock;
static NSDictionary *latestSnapshot;
static NSString *completionError;
static BOOL hasCompletion;
static void initializeState(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ stateLock = [NSLock new]; });
}
void deskody_menu_snapshot(const char *json) {
    if (!json) return;
    initializeState();
    @autoreleasepool {
        NSData *data = [NSData dataWithBytes:json length:strlen(json)];
        id snapshot = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (![snapshot isKindOfClass:NSDictionary.class]) return;
        [stateLock lock]; latestSnapshot = snapshot; [stateLock unlock];
    }
}
static void deliverCompletion(void);
void deskody_menu_result(const char *error) {
    initializeState();
    @autoreleasepool {
        [stateLock lock];
        completionError = error ? [NSString stringWithUTF8String:error] : nil;
        hasCompletion = YES;
        [stateLock unlock];
    }
    // Also when the panel was closed meanwhile, so that it opens ready for the next command.
    dispatch_async(dispatch_get_main_queue(), ^{ deliverCompletion(); });
}

static const CGFloat dmWidth = 326, dmMargin = 14, dmRowHeight = 24;
// A page turns: the panel takes its new height while one content gives way to the other.
static const NSTimeInterval dmResize = .24, dmFadeOut = .1, dmFadeIn = .18, dmFadeGap = .04;
// Content that arrives sooner than this is shown without a word about loading.
static const NSTimeInterval dmPatience = .25;
static CGFloat dmEased(NSTimeInterval passed, NSTimeInterval duration) {
    CGFloat left = 1 - MAX(0, MIN(1, passed / duration));
    return 1 - left * left * left;
}

@interface DeskodyMenuView : NSView
@end
@implementation DeskodyMenuView
- (BOOL)isFlipped { return YES; }
@end

// Fades out over the next page and takes no clicks meanwhile.
@interface DeskodyMenuPage : DeskodyMenuView
@property BOOL leaving;
@end
@implementation DeskodyMenuPage
- (NSView *)hitTest:(NSPoint)point { return self.leaving ? nil : [super hitTest:point]; }
@end

@interface DeskodyMenuSwitch : NSSwitch
@property(copy) NSString *ruleID;
@end
@implementation DeskodyMenuSwitch
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
@end

// A symbol, or an outlined word, that lights up under the pointer.
@interface DeskodyMenuButton : NSButton
@property(nonatomic) BOOL pointed;
@property(nonatomic) BOOL outlined;
@end
@implementation DeskodyMenuButton
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.bordered = NO;
    self.title = @"";
    self.wantsLayer = YES;
    self.layer.cornerRadius = 7;
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect owner:self userInfo:nil]];
    return self;
}
- (void)applyInk {
    self.layer.backgroundColor = dnLayerInk(self, dnInk(self.pointed && self.enabled ? .1 : 0));
    self.layer.borderWidth = self.outlined ? 1 : 0;
    self.layer.borderColor = dnLayerInk(self, dnInk(self.state == NSControlStateValueOn ? .35 : .14));
}
- (void)setPointed:(BOOL)pointed { _pointed = pointed; [self applyInk]; }
- (void)setOutlined:(BOOL)outlined { _outlined = outlined; [self applyInk]; }
- (void)viewDidMoveToWindow { [super viewDidMoveToWindow]; if (self.window) [self applyInk]; }
- (void)viewDidChangeEffectiveAppearance { [super viewDidChangeEffectiveAppearance]; [self applyInk]; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)mouseEntered:(NSEvent *)event { self.pointed = YES; }
- (void)mouseExited:(NSEvent *)event { self.pointed = NO; }
@end

// One of the application's own entries, drawn like a menu item.
@interface DeskodyMenuEntry : NSControl
@property(copy) NSString *title;
@property(copy) NSString *command;
@property(nonatomic) BOOL checked;
@property(nonatomic) BOOL chosen;
@property(copy) void (^onPoint)(DeskodyMenuEntry *entry, BOOL inside);
@end
@implementation DeskodyMenuEntry
- (instancetype)initWithFrame:(NSRect)frame title:(NSString *)title command:(NSString *)command {
    if (!(self = [super initWithFrame:frame])) return nil;
    _title = [title copy];
    _command = [command copy];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect owner:self userInfo:nil]];
    [self setAccessibilityElement:YES];
    [self setAccessibilityRole:NSAccessibilityMenuItemRole];
    [self setAccessibilityLabel:title];
    return self;
}
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)setChosen:(BOOL)chosen { _chosen = chosen; self.needsDisplay = YES; }
- (void)setChecked:(BOOL)checked { _checked = checked; [self setAccessibilityValue:checked ? @1 : @0]; self.needsDisplay = YES; }
- (void)setEnabled:(BOOL)enabled { [super setEnabled:enabled]; self.needsDisplay = YES; }
- (void)drawRect:(NSRect)dirty {
    BOOL lit = self.chosen && self.enabled;
    if (lit) {
        [NSColor.selectedContentBackgroundColor setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 5, 0) xRadius:6 yRadius:6] fill];
    }
    NSColor *color = lit ? NSColor.selectedMenuItemTextColor : self.enabled ? NSColor.labelColor : NSColor.disabledControlTextColor;
    NSDictionary *style = @{NSFontAttributeName:[NSFont menuFontOfSize:13], NSForegroundColorAttributeName:color};
    CGFloat y = floor((self.bounds.size.height - [self.title sizeWithAttributes:style].height) / 2);
    if (self.checked) [@"✓" drawAtPoint:NSMakePoint(14, y) withAttributes:style];
    [self.title drawAtPoint:NSMakePoint(30, y) withAttributes:style];
}
- (void)mouseEntered:(NSEvent *)event { if (self.onPoint) self.onPoint(self, YES); }
- (void)mouseExited:(NSEvent *)event { if (self.onPoint) self.onPoint(self, NO); }
- (void)mouseDown:(NSEvent *)event {}
- (void)mouseUp:(NSEvent *)event {
    if (NSPointInRect([self convertPoint:event.locationInWindow fromView:nil], self.bounds)) [self press];
}
- (void)press { if (self.enabled) [self sendAction:self.action to:self.target]; }
- (BOOL)accessibilityPerformPress { [self press]; return self.enabled; }
@end

@interface DeskodySeekSlider : NSSlider
@property BOOL dragging;
@property(copy) NSString *playerID;
@property(copy) NSString *trackID;
@end
@implementation DeskodySeekSlider
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)mouseDown:(NSEvent *)event {
    self.dragging = YES;
    [super mouseDown:event];
    self.dragging = NO;
}
@end
static NSString *mediaTime(id value) {
    if (![value isKindOfClass:NSNumber.class] || !isfinite([value doubleValue]) || [value doubleValue] < 0) return @"—:—";
    NSInteger seconds = (NSInteger)[value doubleValue];
    if (seconds >= 3600) return [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)(seconds/3600), (long)((seconds/60)%60), (long)(seconds%60)];
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(seconds/60), (long)(seconds%60)];
}
static NSString *textValue(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
static NSString *L(NSDictionary *snapshot, NSString *key) {
    if ([snapshot[@"settings"][@"language"] isEqual:@"tr"]) return key;
    NSString *value = textValue(snapshot[@"translations"][key]);
    return value.length ? value : key;
}
static NSTextField *label(NSView *parent, NSString *text, NSRect frame, BOOL bold) {
    NSTextField *field = [NSTextField labelWithString:text ?: @""];
    field.frame = frame;
    field.font = [NSFont systemFontOfSize:frame.size.height > 19 ? 13 : 11 weight:bold ? NSFontWeightSemibold : NSFontWeightRegular];
    field.textColor = bold ? NSColor.labelColor : NSColor.secondaryLabelColor;
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    field.toolTip = text;
    field.autoresizingMask = NSViewWidthSizable;
    [parent addSubview:field];
    return field;
}
static NSImage *symbol(NSString *name) {
    return [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
}
static NSImageView *icon(NSView *parent, NSString *name, NSRect frame) {
    NSImageView *view = [[NSImageView alloc] initWithFrame:frame];
    view.image = symbol(name);
    view.imageScaling = NSImageScaleProportionallyUpOrDown;
    view.contentTintColor = NSColor.secondaryLabelColor;
    [parent addSubview:view];
    return view;
}
static NSString *jsonText(NSDictionary *value) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:value options:0 error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"";
}

@interface DeskodyNativeMenu : NSObject
@property(strong) NSStatusItem *statusItem;
@property(strong) DeskodyStatusPanel *host;
// What the panel shows; its subviews are built anew each time it opens.
@property(strong) DeskodyMenuView *content;
@property(strong) NSTimer *timer;
@property(strong) NSDictionary *snapshot;
@property(copy) NSString *localError;
// Said after a command, for a few seconds.
@property(copy) NSString *notice;
@property BOOL undoable;
@property NSTimeInterval noticeEnds;
@property BOOL busy;
// Runs when the service has answered the command on its way.
@property(copy) void (^completion)(NSString *error);
@property DeskodyMenuAction callback;
// In place of the rules: "upcoming", "lyrics", "search", "library" or "save". Nil for the rules.
@property(copy) NSString *page;
// The song to save, captured when the user asked.
@property(copy) NSDictionary *saving;
@property(strong) NSSwitch *flow;
@property(strong) NSImageView *flowIcon;
@property(strong) NSTextField *context;
@property(strong) NSTextField *track;
@property(strong) NSTextField *artist;
@property(strong) DeskodyMenuButton *search;
@property(strong) DeskodyMenuButton *library;
@property(strong) DeskodyMenuButton *keep;
@property(strong) DeskodyMenuButton *like;
@property(strong) DeskodyMenuButton *save;
@property(strong) DeskodyMenuButton *previous;
@property(strong) DeskodyMenuButton *back;
@property(strong) DeskodyMenuButton *play;
@property(strong) DeskodyMenuButton *forward;
@property(strong) DeskodyMenuButton *next;
@property(strong) DeskodyMenuButton *repeat;
@property(strong) DeskodyMenuButton *shuffle;
@property(strong) NSImageView *cover;
@property(copy) NSString *artworkSource;
@property(strong) DeskodySeekSlider *seek;
// Keeps the position the user chose until the service has answered.
@property BOOL seeking;
@property(strong) NSTextField *elapsed;
@property(strong) NSTextField *duration;
@property(strong) NSTextField *source;
@property NSTimeInterval lastObserve;
@property(strong) DeskodyMenuButton *resume;
@property(strong) NSTextField *suggestionsHeading;
@property(strong) DeskodyMenuButton *refresh;
@property(strong) NSProgressIndicator *refreshSpinner;
@property(strong) DeskodyNotchSuggestions *suggestions;
@property(strong) DeskodyMenuButton *upcoming;
@property(strong) DeskodyMenuButton *lyrics;
@property(strong) DeskodyNotchDrawer *drawer;
@property(strong) DeskodyNotchSearch *searchView;
@property(strong) NSBox *divider;
// Between the divider and the application's entries; cuts off what does not fit yet.
@property(strong) DeskodyMenuView *pages;
@property(strong) DeskodyMenuPage *rulesPage;
// A picture of the page that is left. The rules leave as themselves.
@property(strong) DeskodyMenuPage *ghost;
@property(strong) NSTimer *animation;
// The time of the animation. A busy moment slows it down instead of making it jump.
@property NSTimeInterval clock;
@property NSTimeInterval steppedAt;
// The room of the pages: as shown, and where it is going.
@property CGFloat shownHeight;
@property CGFloat targetHeight;
@property CGFloat resizeFrom;
@property NSTimeInterval resizedAt;
@property(strong) DeskodyMenuPage *leaving;
@property CGFloat leavingFrom;
@property NSTimeInterval turnedAt;
@property CGFloat arrivingFrom;
@property NSTimeInterval arrivedAt;
// The arriving content is not there yet; the user has been told that it is loading.
@property BOOL awaited;
@property BOOL worded;
// Between two pages: nothing is laid out.
@property BOOL turning;
// Everything is in place, so changes may be animated.
@property BOOL settled;
@property(strong) NSTextField *ruleCount;
@property(strong) NSTextField *rulesHeading;
@property(strong) NSScrollView *ruleScroll;
@property(strong) NSBox *entriesDivider;
@property(strong) NSArray<DeskodyMenuEntry *> *entries;
@property(strong) NSTextField *errorLabel;
@property(strong) DeskodyMenuButton *undo;
@property(strong) NSMutableDictionary<NSString *, DeskodyMenuSwitch *> *ruleSwitches;
@property(strong) NSMutableDictionary<NSString *, NSTextField *> *ruleLabels;
@property(readonly) BOOL open;
- (void)sync;
@end

@implementation DeskodyNativeMenu
- (BOOL)open { return self.host.visible; }
- (NSString *)text:(NSString *)key { return L(self.snapshot, key); }
- (NSDictionary *)player {
    id player = self.snapshot[@"status"][@"player"];
    return [player isKindOfClass:NSDictionary.class] ? player : @{};
}
- (BOOL)offers:(NSString *)key { return [self.snapshot[key] isEqual:@YES]; }
- (NSString *)searchSource { return textValue(self.snapshot[@"searchSource"]); }

// MARK: Commands

- (void)send:(NSString *)action payload:(NSString *)payload enabled:(BOOL)enabled then:(void (^)(NSString *error))completion {
    if (self.busy) return;
    self.busy = YES;
    self.localError = nil;
    self.completion = completion;
    [self sync];
    self.callback(action.UTF8String, payload.UTF8String ?: "", enabled);
}
- (void)send:(NSString *)action rule:(NSString *)rule enabled:(BOOL)enabled { [self send:action payload:rule enabled:enabled then:nil]; }
- (void)entryPressed:(DeskodyMenuEntry *)entry {
    NSString *command = entry.command;
    if ([command isEqual:@"notch"]) {
        [self send:@"notch" rule:nil enabled:[self.snapshot[@"settings"][@"notchEnabled"] isEqual:@NO]];
        return;
    }
    // Like a menu, but reading the state again is of no use to a closed one.
    if (![command isEqual:@"refresh"]) [self.host hide];
    self.callback(command.UTF8String, "", false);
}
- (void)flowChanged:(NSSwitch *)control { [self send:@"enabled" rule:nil enabled:control.state == NSControlStateValueOn]; }
- (void)ruleChanged:(DeskodyMenuSwitch *)control { [self send:@"rule" rule:control.ruleID enabled:control.state == NSControlStateValueOn]; }
- (void)playPressed:(id)sender { [self send:[[self player][@"playing"] isEqual:@YES] ? @"pause" : @"play" rule:nil enabled:NO]; }
- (void)transport:(NSDictionary *)action player:(NSString *)player then:(void (^)(NSString *error))completion {
    [self send:@"transport" payload:jsonText(@{@"playerId":player, @"action":action}) enabled:NO then:completion];
}
- (void)transport:(NSDictionary *)action { [self transport:action player:textValue([self player][@"id"]) then:nil]; }
- (void)nextPressed:(id)sender { [self transport:@{@"kind":@"next"}]; }
- (void)previousPressed:(id)sender { [self transport:@{@"kind":@"previous"}]; }
- (void)seekChanged:(DeskodySeekSlider *)slider {
    if (self.busy) return;
    self.seeking = YES;
    __weak DeskodyNativeMenu *weakSelf = self;
    [self transport:@{@"kind":@"seek", @"position":@(slider.doubleValue), @"trackId":slider.trackID ?: @""} player:slider.playerID ?: @""
        then:^(NSString *error) { (void)error; weakSelf.seeking = NO; }];
}
- (void)skip:(double)seconds {
    [self sync];
    if (!self.seek.enabled || self.seek.dragging) return;
    self.seek.doubleValue = MAX(0, MIN(self.seek.maxValue, self.seek.doubleValue + seconds));
    [self seekChanged:self.seek];
}
- (void)backPressed:(id)sender { [self skip:-10]; }
- (void)forwardPressed:(id)sender { [self skip:10]; }
// Off, the whole list, one song. Some players do not report the last one.
- (NSString *)nextRepeat {
    NSDictionary *player = [self player];
    if ([player[@"repeat"] isEqual:@"off"]) return @"all";
    return [player[@"repeat"] isEqual:@"all"] && [player[@"canRepeatOne"] isEqual:@YES] ? @"one" : @"off";
}
- (void)repeatPressed:(id)sender { [self transport:@{@"kind":@"repeat", @"mode":[self nextRepeat]}]; }
- (void)shufflePressed:(id)sender {
    [self transport:@{@"kind":@"shuffle", @"on":[[self player][@"shuffle"] isEqual:@YES] ? @NO : @YES}];
}
- (void)likePressed:(id)sender {
    NSDictionary *player = [self player];
    [self send:@"like" rule:jsonText(@{@"playerId":textValue(player[@"id"]), @"trackId":textValue(player[@"trackId"]),
        @"liked":[player[@"liked"] isEqual:@YES] ? @NO : @YES}) enabled:NO];
}
- (void)resumePressed:(id)sender {
    NSDictionary *status = self.snapshot[@"status"];
    BOOL stayQuiet = [status[@"mediaInterrupted"] boolValue] && ![status[@"manualOverride"] boolValue];
    [self send:stayQuiet ? @"pause" : @"resumeAutomation" rule:nil enabled:NO];
}
- (void)keepPressed:(id)sender { [self showNotice:nil undoable:NO]; [self send:@"keep" rule:nil enabled:NO]; }
- (void)undoPressed:(id)sender { [self showNotice:nil undoable:NO]; [self send:@"undoKeep" rule:nil enabled:NO]; }
- (void)showNotice:(NSString *)notice undoable:(BOOL)undoable {
    self.notice = notice;
    self.undoable = undoable;
    self.noticeEnds = NSProcessInfo.processInfo.systemUptime + 8;
    if (notice.length) NSAccessibilityPostNotificationWithUserInfo(self.host.panel, NSAccessibilityAnnouncementRequestedNotification,
        @{NSAccessibilityAnnouncementKey: notice, NSAccessibilityPriorityKey: @(NSAccessibilityPriorityMedium)});
    [self sync];
}
- (BOOL)queue:(NSString *)url then:(void (^)(NSString *error))completion {
    if (self.busy) return NO;
    __weak DeskodyNativeMenu *weakSelf = self;
    [self send:@"queue" payload:url enabled:NO then:^(NSString *error) {
        if (!error) [weakSelf.drawer reload];
        completion(error);
    }];
    return YES;
}

// MARK: Pages

- (void)turnTo:(NSString *)page {
    BOOL typed = self.searchView.active, turns = self.settled && page != self.page && ![page isEqual:self.page];
    CGFloat from = turns ? [self leavePageFor:page] : 1;
    self.turning = YES;
    self.page = page;
    self.localError = nil;
    if (![page isEqual:@"save"]) self.saving = nil;
    BOOL searches = [@[@"search", @"library", @"save"] containsObject:page ?: @""];
    BOOL lists = [@[@"upcoming", @"lyrics"] containsObject:page ?: @""];
    if (!lists && self.drawer.kind) [self.drawer closeAnimated:NO];
    self.searchView.active = searches;
    if ([page isEqual:@"library"]) [self.searchView resetForCollectionOf:[self searchSource]];
    else if (searches) [self.searchView resetForSource:[self searchSource] song:[page isEqual:@"save"] ? self.saving[@"title"] : nil];
    self.turning = NO;
    [self sync];
    if (turns) [self arriveFrom:from];
    if (searches) [self.host.panel makeFirstResponder:self.searchView.field];
    else if (typed) [self.host.panel makeFirstResponder:nil];
}
// The button that opened a page closes it.
- (void)toggle:(NSString *)page { [self turnTo:[self.page isEqual:page] ? nil : page]; }
- (void)searchPressed:(id)sender { if (!self.busy) [self toggle:@"search"]; }
- (void)libraryPressed:(id)sender { if (!self.busy) [self toggle:@"library"]; }
- (void)upcomingPressed:(id)sender { [self toggle:@"upcoming"]; }
- (void)lyricsPressed:(id)sender { [self toggle:@"lyrics"]; }
- (void)refreshPressed:(id)sender { [self showNotice:nil undoable:NO]; [self.suggestions refresh]; }
- (void)savePressed:(id)sender {
    if (self.busy) return;
    if ([self.page isEqual:@"save"]) { [self turnTo:nil]; return; }
    NSDictionary *player = [self player];
    self.saving = @{@"playerId":textValue(player[@"id"]), @"trackId":textValue(player[@"trackId"]), @"title":textValue(player[@"track"])};
    [self turnTo:@"save"];
}
// Read again when this changes. Shuffling changes what comes next, but not the words.
- (NSString *)drawerSong {
    NSDictionary *player = [self player];
    NSString *song = [NSString stringWithFormat:@"%@|%@", textValue(player[@"id"]), textValue(player[@"trackId"])];
    return [self.page isEqual:@"lyrics"] ? song : [NSString stringWithFormat:@"%@|%@", song, player[@"shuffle"]];
}
- (BOOL)pageOffered {
    if (!self.page) return YES;
    if ([self.page isEqual:@"upcoming"]) return [self offers:@"hasUpcoming"];
    if ([self.page isEqual:@"lyrics"]) return [self offers:@"hasLyrics"];
    return [self searchSource].length && (![self.page isEqual:@"library"] || [self offers:@"hasCollection"]);
}
// These keep what they have read while the panel is closed.
- (void)createViews {
    __weak DeskodyNativeMenu *weakSelf = self;
    NSString *(^translate)(NSString *) = ^NSString *(NSString *key) { return [weakSelf text:key]; };
    self.suggestions = [[DeskodyNotchSuggestions alloc] initWithFrame:NSMakeRect(dmMargin, 0, 0, 36)];
    self.suggestions.maximum = 7;
    self.suggestions.translate = translate;
    self.suggestions.onRequest = ^(NSUInteger request, BOOL more) {
        weakSelf.callback("suggestions", jsonText(@{@"request":@(request), @"playerId":textValue([weakSelf player][@"id"]), @"more":@(more)}).UTF8String, false);
    };
    self.suggestions.onError = ^(NSString *error) { weakSelf.localError = error; [weakSelf sync]; };
    self.suggestions.onChange = ^{ [weakSelf sync]; };
    self.suggestions.onPlay = ^BOOL (NSDictionary *song) {
        DeskodyNativeMenu *menu = weakSelf;
        if (!menu || menu.busy) return NO;
        [menu send:@"playTarget" payload:jsonText(song) enabled:NO then:^(NSString *error) { (void)error; [weakSelf.suggestions finishPlay]; }];
        return YES;
    };
    self.suggestions.onQueue = ^(NSDictionary *song) {
        [weakSelf queue:song[@"url"] then:^(NSString *error) {
            if (!error) [weakSelf showNotice:[weakSelf text:@"Sıraya eklendi"] undoable:NO];
        }];
    };
    self.suggestions.onRelease = ^{ [weakSelf.host released]; };

    // Their own margins are wider than the panel's.
    self.drawer = [[DeskodyNotchDrawer alloc] initWithFrame:NSMakeRect(dmMargin - 24, 0, dmWidth + 2 * (24 - dmMargin), 0)];
    self.drawer.translate = translate;
    self.drawer.onRequest = ^(NSUInteger request, NSString *kind) {
        NSDictionary *player = [weakSelf player];
        weakSelf.callback(kind.UTF8String, jsonText(@{@"request":@(request), @"playerId":textValue(player[@"id"]),
            @"trackId":textValue(player[@"trackId"])}).UTF8String, false);
    };
    self.drawer.onResize = ^{ [weakSelf layoutContent]; };
    self.drawer.onEdit = ^BOOL (NSString *entry, NSDictionary *edit) {
        DeskodyNativeMenu *menu = weakSelf;
        if (!menu || menu.busy) return NO;
        [menu send:@"queueEdit" payload:jsonText(@{@"playerId":textValue([menu player][@"id"]), @"entry":entry, @"edit":edit}) enabled:NO
            then:^(NSString *error) { [weakSelf.drawer finishEdit:!error]; }];
        return YES;
    };
    self.drawer.onRelease = ^{ [weakSelf.host released]; };

    self.searchView = [[DeskodyNotchSearch alloc] initWithFrame:NSMakeRect(dmMargin - 20, 0, dmWidth + 2 * (20 - dmMargin), 0)];
    self.searchView.translate = translate;
    self.searchView.onSearch = ^(NSUInteger request, NSString *kind, NSString *query) {
        weakSelf.callback("search", jsonText(@{@"request":@(request), @"kind":kind, @"query":query}).UTF8String, false);
    };
    self.searchView.onCollection = ^(NSUInteger request) { weakSelf.callback("collection", jsonText(@{@"request":@(request)}).UTF8String, false); };
    self.searchView.onPlaylists = ^(NSUInteger request) {
        weakSelf.callback("playlists", jsonText(@{@"request":@(request), @"playerId":textValue(weakSelf.saving[@"playerId"]),
            @"trackId":textValue(weakSelf.saving[@"trackId"])}).UTF8String, false);
    };
    self.searchView.onPlay = ^(NSDictionary *item) {
        [weakSelf choose:@"playTarget" payload:jsonText(item) notice:nil];
    };
    self.searchView.onSave = ^(NSDictionary *playlist) {
        DeskodyNativeMenu *menu = weakSelf;
        if (!menu.saving) return;
        [menu choose:@"savePlaylist" payload:jsonText(@{@"playerId":menu.saving[@"playerId"], @"trackId":menu.saving[@"trackId"], @"playlist":playlist[@"id"]})
            notice:[[menu text:@"“{}” listesine kaydedildi"] stringByReplacingOccurrencesOfString:@"{}" withString:playlist[@"title"]]];
    };
    self.searchView.onQueue = ^BOOL (NSDictionary *item) {
        return [weakSelf queue:item[@"url"] then:^(NSString *error) { [weakSelf finishSearchCommand:error]; }];
    };
    self.searchView.onFavorite = ^(NSDictionary *item, BOOL favorite) {
        [weakSelf send:@"favorite" payload:jsonText(item) enabled:favorite then:^(NSString *error) { [weakSelf finishSearchCommand:error]; }];
    };
    self.searchView.onClearRecents = ^{
        [weakSelf send:@"clearRecents" payload:nil enabled:NO then:^(NSString *error) { [weakSelf finishSearchCommand:error]; }];
    };
    self.searchView.onClose = ^{ [weakSelf turnTo:nil]; };
    self.searchView.onResize = ^{ [weakSelf layoutContent]; };
}
// The search explains its own errors.
- (void)finishSearchCommand:(NSString *)error {
    if (!self.searchView.active) return;
    self.localError = nil;
    [self.searchView finishCommand:error];
}
// A result of the search, after which the rules return. A failure leaves the choice open.
- (void)choose:(NSString *)action payload:(NSString *)payload notice:(NSString *)notice {
    __weak DeskodyNativeMenu *weakSelf = self;
    [self send:action payload:payload enabled:NO then:^(NSString *error) {
        DeskodyNativeMenu *menu = weakSelf;
        BOOL searching = menu.searchView.active;
        menu.searchView.busy = NO;
        if (error && searching) { menu.localError = nil; [menu.searchView showError:error]; return; }
        if (error) return;
        if (searching) [menu turnTo:nil];
        if (notice) [menu showNotice:notice undoable:NO];
    }];
    self.searchView.busy = self.busy;
}

// MARK: Content

- (DeskodyMenuButton *)button:(NSString *)name frame:(NSRect)frame action:(SEL)action {
    DeskodyMenuButton *button = [[DeskodyMenuButton alloc] initWithFrame:frame];
    button.image = symbol(name);
    button.imagePosition = NSImageOnly;
    button.target = self; button.action = action;
    [self.content addSubview:button];
    return button;
}
- (NSBox *)line {
    NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(dmMargin, 0, dmWidth - 2 * dmMargin, 1)];
    line.boxType = NSBoxSeparator;
    [self.content addSubview:line];
    return line;
}
- (void)build {
    NSDictionary *settings = self.snapshot[@"settings"] ?: @{};
    NSArray *rules = deskodySortedRules(settings);
    CGFloat right = dmWidth - dmMargin, inner = dmWidth - 2 * dmMargin;
    for (NSView *view in [self.content.subviews copy]) [view removeFromSuperview];
    [self.content setAccessibilityLabel:[self text:@"Deskody hızlı kontrol"]];
    label(self.content, @"Deskody", NSMakeRect(dmMargin, 7, 190, 24), YES);
    self.library = [self button:@"books.vertical" frame:NSMakeRect(right - 58, 5, 28, 24) action:@selector(libraryPressed:)];
    self.search = [self button:@"magnifyingglass" frame:NSMakeRect(right - 28, 5, 28, 24) action:@selector(searchPressed:)];
    self.flowIcon = icon(self.content, @"waveform.circle.fill", NSMakeRect(dmMargin, 41, 30, 30));
    label(self.content, [self text:@"Akış kontrolü"], NSMakeRect(53, 35, 180, 23), YES);
    self.context = label(self.content, @"", NSMakeRect(53, 58, 180, 17), NO);
    self.keep = [self button:@"pin" frame:NSMakeRect(240, 42, 26, 24) action:@selector(keepPressed:)];
    self.flow = [[DeskodyMenuSwitch alloc] initWithFrame:NSMakeRect(272, 42, 38, 24)];
    self.flow.target = self; self.flow.action = @selector(flowChanged:);
    [self.flow setAccessibilityLabel:[self text:@"Akış kontrolü"]];
    [self.content addSubview:self.flow];
    [[self line] setFrameOrigin:NSMakePoint(dmMargin, 87)];
    self.cover = icon(self.content, @"music.note", NSMakeRect(dmMargin, 100, 52, 52));
    self.cover.wantsLayer = YES; self.cover.layer.cornerRadius = 7; self.cover.layer.masksToBounds = YES;
    self.artworkSource = nil;
    self.track = label(self.content, @"", NSMakeRect(77, 96, 235, 23), YES);
    self.artist = label(self.content, @"", NSMakeRect(77, 120, 235, 17), NO);
    self.source = label(self.content, @"", NSMakeRect(77, 138, 235, 15), NO);
    self.source.font = [NSFont systemFontOfSize:10];
    self.seek = [[DeskodySeekSlider alloc] initWithFrame:NSMakeRect(dmMargin, 160, inner, 18)];
    self.seek.minValue = 0; self.seek.maxValue = 1;
    self.seek.continuous = NO;
    self.seek.target = self; self.seek.action = @selector(seekChanged:);
    [self.seek setAccessibilityLabel:[self text:@"Oynatma konumu"]];
    [self.content addSubview:self.seek];
    self.elapsed = label(self.content, @"—:—", NSMakeRect(dmMargin, 180, 95, 15), NO);
    self.duration = label(self.content, @"—:—", NSMakeRect(right - 92, 180, 92, 15), NO);
    self.duration.alignment = NSTextAlignmentRight;
    self.elapsed.font = self.duration.font = [NSFont monospacedDigitSystemFontOfSize:10 weight:NSFontWeightRegular];
    NSRect (^place)(NSUInteger) = ^NSRect (NSUInteger index) { return NSMakeRect(dmMargin + round(index * (inner - 30) / 8), 199, 30, 28); };
    self.like = [self button:@"heart" frame:place(0) action:@selector(likePressed:)];
    self.save = [self button:@"plus.circle" frame:place(1) action:@selector(savePressed:)];
    self.previous = [self button:@"backward.end.fill" frame:place(2) action:@selector(previousPressed:)];
    self.back = [self button:@"gobackward.10" frame:place(3) action:@selector(backPressed:)];
    self.play = [self button:@"play.fill" frame:place(4) action:@selector(playPressed:)];
    self.forward = [self button:@"goforward.10" frame:place(5) action:@selector(forwardPressed:)];
    self.next = [self button:@"forward.end.fill" frame:place(6) action:@selector(nextPressed:)];
    self.repeat = [self button:@"repeat" frame:place(7) action:@selector(repeatPressed:)];
    self.shuffle = [self button:@"shuffle" frame:place(8) action:@selector(shufflePressed:)];
    self.play.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:19 weight:NSFontWeightSemibold];
    [self name:self.previous text:@"Önceki parça"];
    [self name:self.next text:@"Sonraki parça"];
    [self name:self.back text:@"10 saniye geri"];
    [self name:self.forward text:@"10 saniye ileri"];
    [self name:self.save text:@"Listeye kaydet"];
    self.resume = [self button:@"arrow.counterclockwise" frame:NSMakeRect(58, 0, 210, 24) action:@selector(resumePressed:)];
    self.resume.imagePosition = NSImageLeading;
    self.resume.font = [NSFont systemFontOfSize:11];
    self.suggestionsHeading = label(self.content, [self text:@"Önerilen şarkılar"], NSMakeRect(dmMargin, 0, 200, 16), NO);
    self.refresh = [self button:@"arrow.clockwise" frame:NSMakeRect(right - 20, 0, 20, 18) action:@selector(refreshPressed:)];
    self.refresh.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:10 weight:NSFontWeightSemibold];
    self.refresh.contentTintColor = NSColor.secondaryLabelColor;
    [self name:self.refresh text:@"Yenile"];
    self.refreshSpinner = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(5, 4, 10, 10)];
    self.refreshSpinner.style = NSProgressIndicatorStyleSpinning;
    self.refreshSpinner.controlSize = NSControlSizeMini;
    self.refreshSpinner.displayedWhenStopped = NO;
    [self.refresh addSubview:self.refreshSpinner];
    [self.content addSubview:self.suggestions];
    self.upcoming = [self button:@"text.quote" frame:NSMakeRect(dmMargin, 0, 60, 22) action:@selector(upcomingPressed:)];
    self.lyrics = [self button:@"text.quote" frame:NSMakeRect(dmMargin, 0, 60, 22) action:@selector(lyricsPressed:)];
    self.upcoming.imagePosition = self.lyrics.imagePosition = NSNoImage;
    self.upcoming.outlined = self.lyrics.outlined = YES;
    self.divider = [self line];
    self.pages = [[DeskodyMenuView alloc] initWithFrame:NSMakeRect(0, 0, dmWidth, self.shownHeight)];
    self.pages.wantsLayer = YES;
    self.pages.layer.masksToBounds = YES;
    [self.content addSubview:self.pages];
    self.rulesPage = [[DeskodyMenuPage alloc] initWithFrame:NSZeroRect];
    [self.pages addSubview:self.rulesPage];
    [self.pages addSubview:self.drawer];
    [self.pages addSubview:self.searchView];
    self.leaving = self.ghost = nil;
    [self buildRules:rules];
    self.errorLabel = label(self.pages, @"", NSMakeRect(dmMargin, 0, inner, 32), NO);
    self.errorLabel.maximumNumberOfLines = 2;
    self.errorLabel.lineBreakMode = NSLineBreakByWordWrapping;
    self.undo = [self button:@"arrow.uturn.backward" frame:NSMakeRect(right - 80, 0, 80, 22) action:@selector(undoPressed:)];
    [self.pages addSubview:self.undo];
    self.undo.imagePosition = NSNoImage;
    self.undo.font = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold];
    self.undo.title = [self text:@"Geri al"];
    self.undo.outlined = YES;
    self.entriesDivider = [self line];
    NSMutableArray *entries = [NSMutableArray new];
    __weak DeskodyNativeMenu *weakSelf = self;
    // Translated by the application; absent while this version is the newest.
    NSString *update = textValue(self.snapshot[@"update"]);
    NSArray *choices = @[@[update, @"update"], @[[self text:@"Deskody’yi aç…"], @"open"], @[[self text:@"Notch’u göster"], @"notch"],
        @[[self text:@"Durumu yenile"], @"refresh"], @[[self text:@"Deskody’den çık"], @"quit"]];
    for (NSArray *choice in choices) {
        if (![choice[0] length]) continue;
        DeskodyMenuEntry *entry = [[DeskodyMenuEntry alloc] initWithFrame:NSMakeRect(0, 0, dmWidth, dmRowHeight) title:choice[0] command:choice[1]];
        entry.target = self; entry.action = @selector(entryPressed:);
        entry.onPoint = ^(DeskodyMenuEntry *pointed, BOOL inside) {
            for (DeskodyMenuEntry *other in weakSelf.entries) other.chosen = inside && other == pointed;
        };
        [self.content addSubview:entry];
        [entries addObject:entry];
    }
    self.entries = entries;
}
- (void)buildRules:(NSArray *)rules {
    CGFloat height = MAX(36, rules.count * 48.0);
    self.rulesHeading = label(self.rulesPage, [self text:@"Kurallar"], NSMakeRect(dmMargin, 8, 160, 23), YES);
    self.ruleCount = label(self.rulesPage, @"", NSMakeRect(dmWidth - dmMargin - 105, 11, 105, 18), NO);
    self.ruleCount.alignment = NSTextAlignmentRight;
    self.ruleScroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 34, dmWidth, MIN(240, height))];
    self.ruleScroll.drawsBackground = NO; self.ruleScroll.hasVerticalScroller = YES; self.ruleScroll.autohidesScrollers = YES;
    self.ruleScroll.scrollerStyle = NSScrollerStyleOverlay;
    DeskodyMenuView *list = [[DeskodyMenuView alloc] initWithFrame:NSMakeRect(0, 0, dmWidth, height)];
    self.ruleSwitches = [NSMutableDictionary new]; self.ruleLabels = [NSMutableDictionary new];
    for (NSUInteger index = 0; index < rules.count; index++) {
        NSDictionary *rule = rules[index]; NSString *rid = textValue(rule[@"id"]);
        CGFloat y = index * 48;
        icon(list, [rule[@"action"][@"kind"] isEqual:@"pause"] ? @"pause.circle" : @"headphones", NSMakeRect(17, y + 10, 25, 25));
        label(list, textValue(rule[@"name"]), NSMakeRect(53, y + 3, 210, 23), YES);
        self.ruleLabels[rid] = label(list, deskodyMatcherName(rule[@"matcher"]), NSMakeRect(53, y + 26, 212, 17), NO);
        DeskodyMenuSwitch *control = [[DeskodyMenuSwitch alloc] initWithFrame:NSMakeRect(272, y + 12, 38, 24)];
        control.ruleID = rid; control.target = self; control.action = @selector(ruleChanged:);
        [control setAccessibilityLabel:[textValue(rule[@"name"]) stringByAppendingString:[self text:@" kuralı"]]];
        [list addSubview:control]; self.ruleSwitches[rid] = control;
    }
    if (!rules.count) label(list, [self text:@"İlk kuralını Deskody’de oluştur."], NSMakeRect(dmMargin, 8, 294, 20), NO);
    self.ruleScroll.documentView = list;
    [self.rulesPage addSubview:self.ruleScroll];
    [self.rulesPage setFrameSize:NSMakeSize(dmWidth, NSMaxY(self.ruleScroll.frame) + 4)];
}
// From the top down; only what is shown takes room.
- (void)layoutContent {
    if (!self.entries || self.turning) return;
    CGFloat y = 233, inner = dmWidth - 2 * dmMargin;
    if (!self.resume.hidden) { [self.resume setFrameOrigin:NSMakePoint(58, y - 2)]; y += 26; }
    if (!self.suggestionsHeading.hidden) {
        [self.suggestionsHeading setFrameOrigin:NSMakePoint(dmMargin, y + 2)];
        [self.refresh setFrameOrigin:NSMakePoint(dmWidth - dmMargin - 20, y)];
        self.suggestions.frame = NSMakeRect(dmMargin, y + 22, [self.suggestions widthIn:inner], 36);
        y += 68;
    }
    if (!self.upcoming.hidden || !self.lyrics.hidden) {
        [self.upcoming setFrameOrigin:NSMakePoint(dmMargin, y)];
        [self.lyrics setFrameOrigin:NSMakePoint(dmWidth - dmMargin - NSWidth(self.lyrics.frame), y)];
        y += 32;
    }
    [self.divider setFrameOrigin:NSMakePoint(dmMargin, y)];
    self.rulesPage.hidden = self.page && self.leaving != self.rulesPage;
    self.searchView.hidden = !self.searchView.active;
    CGFloat height = NSHeight(self.rulesPage.frame);
    if (self.drawer.kind) {
        // The drawer begins with a line of its own, which the divider replaces.
        height = self.drawer.desiredHeight - 1;
        self.drawer.frame = NSMakeRect(NSMinX(self.drawer.frame), -1, NSWidth(self.drawer.frame), height + 1);
    } else if (self.searchView.active) {
        height = 4 + self.searchView.desiredHeight;
        self.searchView.frame = NSMakeRect(NSMinX(self.searchView.frame), 4, NSWidth(self.searchView.frame), height - 4);
    }
    self.errorLabel.hidden = !self.errorLabel.stringValue.length;
    if (!self.errorLabel.hidden) {
        CGFloat width = self.undo.hidden ? inner : inner - 88;
        self.errorLabel.frame = NSMakeRect(dmMargin, height + 2, width, 32);
        [self.undo setFrameOrigin:NSMakePoint(dmWidth - dmMargin - 80, height + 4)];
        height += 38;
    }
    // Loading takes the room there was: the panel must not shrink only to grow again.
    if (self.settled && [self pageLoading]) height = MAX(height, self.targetHeight);
    [self resizePagesTo:ceil(height)];
    if (self.awaited && !self.drawer.loading) [self animate];
    self.pages.frame = NSMakeRect(0, y, dmWidth, self.shownHeight);
    y += self.shownHeight;
    [self.entriesDivider setFrameOrigin:NSMakePoint(dmMargin, y + 2)];
    y += 8;
    for (DeskodyMenuEntry *entry in self.entries) { [entry setFrameOrigin:NSMakePoint(0, y)]; y += dmRowHeight; }
    y += 6;
    if (self.content.frame.size.height != y) [self.content setFrameSize:NSMakeSize(dmWidth, y)];
    if (self.open) [self.host layout];
}

// MARK: Turning a page

- (NSView *)pageView { return !self.page ? self.rulesPage : self.drawer.kind ? self.drawer : self.searchView; }
- (BOOL)pageLoading { return self.drawer.kind ? self.drawer.loading : self.searchView.loading; }
- (void)resizePagesTo:(CGFloat)height {
    if (height == self.targetHeight) return;
    self.targetHeight = height;
    self.resizeFrom = self.shownHeight;
    self.resizedAt = self.clock;
    if (self.settled && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) [self animate];
    else self.shownHeight = height;
}
// Returns how visible the next page already is: it may just have been left itself.
- (CGFloat)leavePageFor:(NSString *)page {
    CGFloat from = !page && self.leaving == self.rulesPage ? self.rulesPage.alphaValue : 0;
    NSView *view = [self pageView];
    CGFloat alpha = view.alphaValue;
    [self.ghost removeFromSuperview];
    self.ghost = nil;
    if (view == self.rulesPage) self.leaving = self.rulesPage;
    else {
        self.ghost = [[DeskodyMenuPage alloc] initWithFrame:view.frame];
        NSBitmapImageRep *picture = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
        if (picture) {
            [view cacheDisplayInRect:view.bounds toBitmapImageRep:picture];
            NSImage *image = [[NSImage alloc] initWithSize:view.bounds.size];
            [image addRepresentation:picture];
            NSImageView *shown = [NSImageView imageViewWithImage:image];
            shown.frame = self.ghost.bounds;
            [shown setAccessibilityElement:NO];
            [self.ghost addSubview:shown];
        }
        [self.pages addSubview:self.ghost];
        self.leaving = self.ghost;
    }
    self.leaving.leaving = YES;
    self.leaving.alphaValue = self.leavingFrom = alpha;
    self.turnedAt = self.clock;
    return from;
}
- (void)arriveFrom:(CGFloat)alpha {
    if (!self.page) self.rulesPage.leaving = NO;
    self.arrivingFrom = alpha;
    self.arrivedAt = self.turnedAt + dmFadeGap;
    self.awaited = YES;
    self.worded = NO;
    [self pageView].alphaValue = alpha;
    [self animate];
}
- (void)animate {
    if (self.animation) return;
    self.steppedAt = CACurrentMediaTime();
    __weak DeskodyNativeMenu *weakSelf = self;
    self.animation = [NSTimer timerWithTimeInterval:1 / 120.0 repeats:YES block:^(NSTimer *timer) { (void)timer; [weakSelf step]; }];
    [NSRunLoop.mainRunLoop addTimer:self.animation forMode:NSRunLoopCommonModes];
}
- (void)step {
    NSTimeInterval real = CACurrentMediaTime(), now = self.clock += MIN(1 / 60.0, real - self.steppedAt);
    self.steppedAt = real;
    NSView *view = [self pageView];
    if (self.leaving) {
        CGFloat gone = MAX(0, MIN(1, (now - self.turnedAt) / dmFadeOut));
        self.leaving.alphaValue = self.leavingFrom * (1 - gone);
        if (gone == 1) [self endLeaving];
    }
    if (self.awaited) {
        // The search field is of use at once; only a list waits for its content.
        if (self.drawer.loading) {
            if (now - self.turnedAt < dmPatience) self.arrivedAt = now; else self.worded = YES;
        } else {
            if (self.worded) { self.arrivingFrom = 0; self.arrivedAt = now; }
            self.awaited = NO;
        }
    }
    CGFloat arrived = dmEased(now - self.arrivedAt, dmFadeIn);
    view.alphaValue = self.arrivingFrom + (1 - self.arrivingFrom) * arrived;
    CGFloat resized = dmEased(now - self.resizedAt, dmResize);
    // Whole points keep the entries and the lower edge of the panel together.
    self.shownHeight = resized == 1 ? self.targetHeight : round(self.resizeFrom + (self.targetHeight - self.resizeFrom) * resized);
    [self layoutContent];
    if (!self.leaving && (!self.awaited || self.worded) && arrived == 1 && self.shownHeight == self.targetHeight) {
        [self.animation invalidate];
        self.animation = nil;
    }
}
- (void)endLeaving {
    self.leaving.leaving = NO;
    if (self.leaving == self.rulesPage) self.rulesPage.alphaValue = 1;
    [self.ghost removeFromSuperview];
    self.leaving = self.ghost = nil;
}
- (void)endAnimation {
    [self.animation invalidate];
    self.animation = nil;
    [self endLeaving];
    self.awaited = NO;
    self.arrivingFrom = 1;
    self.shownHeight = self.targetHeight;
    self.rulesPage.alphaValue = self.drawer.alphaValue = self.searchView.alphaValue = 1;
}
- (void)name:(NSButton *)button text:(NSString *)key {
    button.toolTip = [self text:key];
    [button setAccessibilityLabel:button.toolTip];
}

// MARK: State

- (void)sync {
    [stateLock lock];
    NSDictionary *snapshot = latestSnapshot;
    BOOL completed = hasCompletion;
    NSString *error = completionError;
    hasCompletion = NO;
    [stateLock unlock];
    NSDictionary *earlier = self.snapshot;
    if (snapshot) self.snapshot = snapshot;
    if (completed) {
        void (^completion)(NSString *) = self.completion;
        self.busy = NO;
        self.completion = nil;
        self.localError = error;
        if (completion) completion(error);
    }
    if (!self.open || !self.entries) return;
    // Another language, or a rule the pin has just added.
    if (snapshot != earlier && (![textValue(earlier[@"settings"][@"language"]) isEqual:textValue(snapshot[@"settings"][@"language"])]
        || ![([earlier[@"settings"][@"rules"] valueForKey:@"id"] ?: @[]) isEqual:[snapshot[@"settings"][@"rules"] valueForKey:@"id"] ?: @[]])) {
        [self build];
        if (![textValue(earlier[@"settings"][@"language"]) isEqual:textValue(snapshot[@"settings"][@"language"])] && self.page) {
            [self turnTo:nil];
            return;
        }
    }
    if (![self pageOffered]) { [self turnTo:nil]; return; }
    if (self.notice && NSProcessInfo.processInfo.systemUptime > self.noticeEnds) self.notice = nil;
    [self syncFlow];
    [self syncPlayer];
    [self syncTimeline];
    [self syncPages];
    [self syncRules];
    NSString *message = self.localError ?: textValue(self.snapshot[@"status"][@"error"]);
    BOOL noticed = !message.length && self.notice.length;
    self.errorLabel.stringValue = self.errorLabel.toolTip = noticed ? self.notice : message;
    self.errorLabel.textColor = noticed ? NSColor.secondaryLabelColor : NSColor.systemRedColor;
    self.undo.hidden = !noticed || !self.undoable;
    self.undo.enabled = !self.busy;
    for (DeskodyMenuEntry *entry in self.entries) {
        if ([entry.command isEqual:@"notch"]) {
            BOOL shown = ![self.snapshot[@"settings"][@"notchEnabled"] isEqual:@NO];
            if (entry.checked != shown) entry.checked = shown;
        }
        BOOL enabled = !self.busy || [@[@"open", @"quit"] containsObject:entry.command];
        if (entry.enabled != enabled) entry.enabled = enabled;
    }
    [self layoutContent];
    if (NSDate.timeIntervalSinceReferenceDate - self.lastObserve > 2.5) {
        self.lastObserve = NSDate.timeIntervalSinceReferenceDate;
        self.callback("observe", "", false);
    }
}
- (void)syncFlow {
    NSDictionary *status = self.snapshot[@"status"] ?: @{}, *player = [self player];
    BOOL enabled = [self.snapshot[@"settings"][@"enabled"] boolValue];
    if (!self.busy) self.flow.state = enabled ? NSControlStateValueOn : NSControlStateValueOff;
    self.flow.enabled = !self.busy;
    self.flowIcon.contentTintColor = enabled ? NSColor.controlAccentColor : NSColor.secondaryLabelColor;
    NSString *app = textValue(status[@"context"][@"app"]);
    self.context.stringValue = [status[@"mediaInterrupted"] boolValue] ? [self text:textValue(status[@"decision"])]
        : !enabled ? [self text:@"Kapalı · Müzik sende"] : app.length ? app : [self text:@"Bağlam bekleniyor"];
    self.context.toolTip = self.context.stringValue;
    // The pin needs music it can start again, and does something only while flow control is on.
    NSDictionary *keep = [status[@"keep"] isKindOfClass:NSDictionary.class] ? status[@"keep"] : nil;
    BOOL kept = [keep[@"kept"] isEqual:@YES];
    NSString *music = textValue(keep[@"music"][@"title"]);
    self.keep.hidden = !keep || !enabled;
    self.keep.enabled = !self.busy && !kept;
    self.keep.image = symbol(kept ? @"pin.fill" : @"pin");
    [self name:self.keep text:kept ? @"Bu uygulamada hep bu çalıyor" : @"Bu uygulamada hep bunu çal"];
    if (!kept && music.length) {
        self.keep.toolTip = [NSString stringWithFormat:@"%@: %@", self.keep.toolTip, music];
        [self.keep setAccessibilityLabel:self.keep.toolTip];
    }
    BOOL manualPause = [status[@"manualOverride"] boolValue];
    BOOL stayQuiet = !manualPause && [status[@"mediaInterrupted"] boolValue] && [player[@"canPause"] boolValue];
    self.resume.title = [self text:stayQuiet ? @"Sessiz kal" : @"Otomasyona dön"];
    self.resume.image = symbol(stayQuiet ? @"speaker.slash" : @"arrow.counterclockwise");
    self.resume.hidden = !manualPause && !stayQuiet;
    self.resume.enabled = !self.busy && enabled;
}
- (void)syncPlayer {
    NSDictionary *status = self.snapshot[@"status"] ?: @{}, *player = [self player], *pointed = self.suggestions.pointed;
    BOOL playing = [player[@"playing"] isEqual:@YES], ready = !self.busy;
    // The suggestion under the pointer is named in place of the current song.
    self.track.stringValue = pointed ? pointed[@"title"] : textValue(player[@"track"]).length ? player[@"track"] : [self text:@"Oynatıcı bekleniyor"];
    self.artist.stringValue = pointed ? pointed[@"artist"] : textValue(player[@"artist"]).length ? player[@"artist"]
        : textValue(player[@"name"]).length ? player[@"name"] : [self text:@"Spotify veya YouTube Music’i aç"];
    self.source.stringValue = pointed ? [self text:@"Önerilen şarkılar"] : [self text:textValue(player[@"name"])];
    self.track.toolTip = self.track.stringValue; self.artist.toolTip = self.artist.stringValue;
    self.play.image = symbol(playing ? @"pause.fill" : @"play.fill");
    [self name:self.play text:playing ? @"Müziği duraklat" : [status[@"mediaInterrupted"] boolValue] ? @"Bu sefer devam et" : @"Müziği çal"];
    self.play.enabled = ready && [player[playing ? @"canPause" : @"canPlay"] boolValue];
    self.previous.enabled = ready && [player[@"canPrevious"] boolValue];
    self.next.enabled = ready && [player[@"canNext"] boolValue];
    // Hidden unless the player reports them.
    BOOL liked = [player[@"liked"] isEqual:@YES], shuffling = [player[@"shuffle"] isEqual:@YES];
    self.like.hidden = ![player[@"liked"] isKindOfClass:NSNumber.class];
    self.like.enabled = ready;
    self.like.image = symbol(liked ? @"heart.fill" : @"heart");
    self.like.contentTintColor = liked ? NSColor.systemPinkColor : nil;
    [self name:self.like text:liked ? @"Beğeniyi geri al" : @"Şarkıyı beğen"];
    self.save.hidden = ![player[@"canSave"] isEqual:@YES] || ![self searchSource].length;
    self.save.enabled = ready;
    self.shuffle.hidden = ![player[@"shuffle"] isKindOfClass:NSNumber.class];
    self.shuffle.enabled = ready;
    self.shuffle.contentTintColor = shuffling ? NSColor.controlAccentColor : NSColor.secondaryLabelColor;
    [self name:self.shuffle text:shuffling ? @"Karıştırmayı kapat" : @"Karıştırmayı aç"];
    NSString *repeat = textValue(player[@"repeat"]), *following = [self nextRepeat];
    self.repeat.hidden = !repeat.length;
    self.repeat.enabled = ready;
    self.repeat.image = symbol([repeat isEqual:@"one"] ? @"repeat.1" : @"repeat");
    self.repeat.contentTintColor = [repeat isEqual:@"off"] ? NSColor.secondaryLabelColor : NSColor.controlAccentColor;
    [self name:self.repeat text:[following isEqual:@"all"] ? @"Listeyi tekrarla" : [following isEqual:@"one"] ? @"Bu şarkıyı tekrarla" : @"Tekrarı kapat"];
    [self syncArtwork:textValue(player[@"artwork"])];
}
- (void)syncTimeline {
    NSDictionary *player = [self player];
    id rawDuration = player[@"duration"], rawPosition = player[@"position"];
    BOOL timeline = [rawDuration isKindOfClass:NSNumber.class] && [rawPosition isKindOfClass:NSNumber.class] && [rawDuration doubleValue] > 0;
    if (!self.seek.dragging && !self.seeking) {
        double position = timeline ? [rawPosition doubleValue] : 0;
        if (timeline && [player[@"playing"] isEqual:@YES] && [player[@"sampledAt"] isKindOfClass:NSNumber.class])
            position += MAX(0, MIN(15, NSDate.date.timeIntervalSince1970 - [player[@"sampledAt"] doubleValue]));
        self.seek.maxValue = timeline ? MAX(0, [rawDuration doubleValue] - 0.05) : 1;
        self.seek.doubleValue = MAX(0, MIN(self.seek.maxValue, position));
        self.seek.playerID = textValue(player[@"id"]);
        self.seek.trackID = textValue(player[@"trackId"]);
    }
    if (!self.seek.dragging) self.seek.enabled = !self.busy && timeline && [player[@"canSeek"] boolValue];
    self.back.enabled = self.forward.enabled = self.seek.enabled;
    self.elapsed.stringValue = timeline ? mediaTime(@(self.seek.doubleValue)) : @"—:—";
    id labelDuration = player[@"displayDuration"] ?: rawDuration;
    self.duration.stringValue = mediaTime([labelDuration isKindOfClass:NSNumber.class] && [labelDuration doubleValue] > 0
        ? @(ceil([labelDuration doubleValue])) : nil);
    self.seek.toolTip = [self text:timeline && [player[@"canSeek"] boolValue] ? @"Oynatma konumu" : @"Bu parçada konum değiştirme desteklenmiyor"];
    [self.seek setAccessibilityValueDescription:[NSString stringWithFormat:@"%@ / %@", self.elapsed.stringValue, self.duration.stringValue]];
}
- (void)syncArtwork:(NSString *)artwork {
    if (self.artworkSource && [artwork isEqual:self.artworkSource]) return;
    self.artworkSource = artwork;
    CGImageRef decoded = artwork.length ? dnCoverImage(artwork) : NULL;
    self.cover.image = decoded ? [[NSImage alloc] initWithCGImage:decoded size:NSZeroSize] : symbol(@"music.note");
    self.cover.contentTintColor = decoded ? nil : NSColor.secondaryLabelColor;
    if (decoded) CGImageRelease(decoded);
    [self.cover setAccessibilityLabel:[self text:@"Albüm kapağı"]];
}
- (void)syncPages {
    NSDictionary *player = [self player];
    BOOL canQueue = [player[@"canQueue"] isEqual:@YES], suggests = [self offers:@"hasSuggestions"];
    self.suggestions.active = YES;
    self.suggestions.canQueue = canQueue;
    [self.suggestions offerFor:suggests ? textValue(player[@"id"]) : nil inUse:YES];
    // The room is kept while the first songs are on their way, so that nothing jumps.
    self.suggestionsHeading.hidden = !suggests || (self.suggestions.answered && !self.suggestions.covers.count);
    BOOL refreshing = self.suggestions.refreshing;
    self.refresh.hidden = self.suggestionsHeading.hidden || !self.suggestions.covers.count;
    self.refresh.enabled = !refreshing;
    self.refresh.imagePosition = refreshing ? NSNoImage : NSImageOnly;
    if (refreshing) [self.refreshSpinner startAnimation:nil]; else [self.refreshSpinner stopAnimation:nil];

    CGFloat width = 0;
    for (DeskodyMenuButton *button in @[self.upcoming, self.lyrics]) {
        BOOL words = button == self.lyrics, shown = [self.page isEqual:words ? @"lyrics" : @"upcoming"];
        button.hidden = ![self offers:words ? @"hasLyrics" : @"hasUpcoming"];
        NSString *title = [self text:words ? @"Sözler" : @"Sıradakiler"];
        NSFont *font = [NSFont systemFontOfSize:11 weight:NSFontWeightMedium];
        button.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{NSFontAttributeName:font,
            NSForegroundColorAttributeName:shown ? NSColor.labelColor : NSColor.secondaryLabelColor}];
        button.state = shown ? NSControlStateValueOn : NSControlStateValueOff;
        [button applyInk];
        button.toolTip = shown ? [self text:words ? @"Sözleri kapat" : @"Sıradakileri kapat"] : title;
        [button setAccessibilityLabel:title];
        [button setAccessibilityExpanded:shown];
        width = MAX(width, ceil([title sizeWithAttributes:@{NSFontAttributeName:font}].width) + 18);
    }
    // One width for both, so that they mirror each other.
    [self.upcoming setFrameSize:NSMakeSize(width, 22)];
    [self.lyrics setFrameSize:NSMakeSize(width, 22)];
    if ([@[@"upcoming", @"lyrics"] containsObject:self.page ?: @""]) [self.drawer open:self.page song:[self drawerSong]];

    self.searchView.canQueue = canQueue;
    self.searchView.library = self.snapshot[@"library"];
    BOOL searching = [self.page isEqual:@"search"], browsing = [self.page isEqual:@"library"], saving = [self.page isEqual:@"save"];
    self.search.hidden = ![self searchSource].length;
    self.search.image = symbol(searching ? @"xmark" : @"magnifyingglass");
    [self name:self.search text:searching ? @"Aramayı kapat" : @"Müzik ara"];
    self.library.hidden = self.search.hidden || ![self offers:@"hasCollection"];
    self.library.image = symbol(browsing ? @"xmark" : @"books.vertical");
    [self name:self.library text:browsing ? @"Kitaplığı kapat" : @"Kitaplık"];
    self.save.image = symbol(saving ? @"xmark.circle" : @"plus.circle");
    [self name:self.save text:saving ? @"Liste seçimini kapat" : @"Listeye kaydet"];
}
- (void)syncRules {
    NSDictionary *settings = self.snapshot[@"settings"] ?: @{}, *status = self.snapshot[@"status"] ?: @{};
    BOOL enabled = [settings[@"enabled"] boolValue];
    NSUInteger count = 0;
    for (NSDictionary *rule in settings[@"rules"]) {
        NSString *rid = textValue(rule[@"id"]);
        BOOL on = [rule[@"enabled"] boolValue];
        count += on;
        if (!self.busy) self.ruleSwitches[rid].state = on ? NSControlStateValueOn : NSControlStateValueOff;
        self.ruleSwitches[rid].enabled = !self.busy;
        BOOL active = enabled && on && [status[@"activeRule"] isEqual:rid];
        self.ruleLabels[rid].stringValue = [NSString stringWithFormat:@"%@%@", active ? [self text:@"Şu anda · "] : @"", deskodyMatcherName(rule[@"matcher"])];
    }
    self.ruleCount.stringValue = [NSString stringWithFormat:[self text:@"%lu / %lu açık"], (unsigned long)count, (unsigned long)[settings[@"rules"] count]];
}

// MARK: Opening and closing

- (BOOL)handleKey:(NSEvent *)event {
    // The search field has keys of its own.
    if ([self.host.panel.firstResponder isKindOfClass:NSText.class]) return NO;
    NSUInteger count = self.entries.count, chosen = NSNotFound;
    for (NSUInteger i = 0; i < count; i++) if (self.entries[i].chosen) chosen = i;
    switch (event.keyCode) {
        case 53: if (self.page) [self turnTo:nil]; else [self.host hide]; return YES;
        case 125: case 126: {
            BOOL down = event.keyCode == 125;
            NSUInteger next = chosen == NSNotFound ? (down ? 0 : count - 1) : (chosen + (down ? 1 : count - 1)) % count;
            for (NSUInteger i = 0; i < count; i++) self.entries[i].chosen = i == next;
            [self.entries[next] scrollRectToVisible:self.entries[next].bounds];
            return YES;
        }
        case 36: case 76: if (chosen != NSNotFound) [self.entries[chosen] press]; return YES;
        default: return NO;
    }
}
- (void)opened {
    [self build];
    self.localError = self.notice = nil;
    self.lastObserve = 0;
    [self sync];
    NSDictionary *player = [self player];
    // Old ones are renewed for the next time; those on screen never change under the pointer.
    [self.suggestions begin];
    [self.suggestions offerFor:[self offers:@"hasSuggestions"] ? textValue(player[@"id"]) : nil inUse:NO];
    [self sync];
    self.arrivingFrom = 1;
    self.settled = YES;
    __weak DeskodyNativeMenu *weakSelf = self;
    self.timer = [NSTimer timerWithTimeInterval:.12 repeats:YES block:^(NSTimer *timer) { (void)timer; [weakSelf sync]; }];
    // Also while a slider or a context menu runs its own loop.
    [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
}
- (void)closed {
    [self.timer invalidate]; self.timer = nil;
    self.settled = NO;
    [self endAnimation];
    self.suggestions.active = NO;
    [self.drawer cancelDrag];
    [self turnTo:nil];
}
@end

static DeskodyNativeMenu *nativeMenu;
static void deliverCompletion(void) { [nativeMenu sync]; }
bool deskody_menu_create(void *status_item, DeskodyMenuAction callback) {
    if (!NSThread.isMainThread || !status_item || !callback || nativeMenu) return false;
    initializeState();
    DeskodyNativeMenu *menu = nativeMenu = [DeskodyNativeMenu new];
    menu.statusItem = (__bridge NSStatusItem *)status_item;
    menu.callback = callback;
    menu.content = [[DeskodyMenuView alloc] initWithFrame:NSMakeRect(0, 0, dmWidth, 480)];
    [menu createViews];
    menu.host = [[DeskodyStatusPanel alloc] initWithStatusItem:menu.statusItem content:menu.content];
    __weak DeskodyNativeMenu *weakMenu = menu;
    menu.host.onOpen = ^{ [weakMenu opened]; };
    menu.host.onClose = ^{ [weakMenu closed]; };
    menu.host.holding = ^BOOL { return weakMenu.drawer.holding || weakMenu.suggestions.holding; };
    menu.host.onKey = ^BOOL (NSEvent *event) { return [weakMenu handleKey:event]; };
    return true;
}
void deskody_menu_hide(void) {
    if (NSThread.isMainThread) [nativeMenu.host hide];
}
static void deliver(const char *json, void (^receive)(NSDictionary *payload)) {
    if (!json) return;
    @autoreleasepool {
        id payload = [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:json length:strlen(json)] options:0 error:nil];
        if ([payload isKindOfClass:NSDictionary.class]) dispatch_async(dispatch_get_main_queue(), ^{ receive(payload); });
    }
}
void deskody_menu_search(const char *json) { deliver(json, ^(NSDictionary *payload) { [nativeMenu.searchView receive:payload]; }); }
void deskody_menu_drawer(const char *json) { deliver(json, ^(NSDictionary *payload) { [nativeMenu.drawer receive:payload]; }); }
void deskody_menu_suggestions(const char *json) { deliver(json, ^(NSDictionary *payload) { [nativeMenu.suggestions receive:payload]; }); }
void deskody_menu_kept(const char *message) {
    if (!message) return;
    @autoreleasepool {
        NSString *notice = [NSString stringWithUTF8String:message];
        dispatch_async(dispatch_get_main_queue(), ^{ [nativeMenu showNotice:notice undoable:YES]; });
    }
}
void deskody_menu_destroy(void) {
    if (!NSThread.isMainThread || !nativeMenu) return;
    [nativeMenu.host destroy];
    nativeMenu = nil;
}
