#import <QuartzCore/QuartzCore.h>
#import "notch_search.h"

static const CGFloat dnFieldTop = 6, dnFieldHeight = 30, dnMargin = 20;
static const CGFloat dnRowHeight = 40, dnBottom = 10;
static const NSTimeInterval dnSearchDelay = .35;

static NSString *dnSearchText(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
static NSColor *dnWhite(CGFloat alpha) { return [NSColor colorWithWhite:1 alpha:alpha]; }
static NSTextField *dnSearchLabel(NSView *parent, NSRect frame, NSFont *font, NSColor *color) {
    NSTextField *label = [NSTextField labelWithString:@""];
    label.frame = frame;
    label.font = font;
    label.textColor = color;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    [parent addSubview:label];
    return label;
}

@interface DeskodyNotchResults : NSView
@end
@implementation DeskodyNotchResults
- (BOOL)isFlipped { return YES; }
@end

@interface DeskodyNotchResult : NSButton
@property(copy) NSString *url;
@property(strong) NSImageView *cover;
@property(strong) NSImageView *playIcon;
@property(copy) void (^onHover)(void);
@property(nonatomic) BOOL chosen;
@end
@implementation DeskodyNotchResult
- (instancetype)initWithFrame:(NSRect)frame track:(NSDictionary *)track kind:(NSString *)kind {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.bordered = NO;
    self.title = @"";
    self.wantsLayer = YES;
    self.layer.cornerRadius = 9;
    _url = [dnSearchText(track[@"url"]) copy];
    NSString *title = dnSearchText(track[@"title"]), *artist = dnSearchText(track[@"artist"]);
    CGFloat height = frame.size.height, text = 46, width = frame.size.width - text - 34;

    _cover = [[NSImageView alloc] initWithFrame:NSMakeRect(8, (height - 30) / 2, 30, 30)];
    _cover.wantsLayer = YES;
    _cover.layer.cornerRadius = 5;
    _cover.layer.masksToBounds = YES;
    _cover.layer.backgroundColor = dnWhite(.08).CGColor;
    _cover.contentTintColor = dnWhite(.4);
    _cover.image = [NSImage imageWithSystemSymbolName:[kind isEqual:@"playlist"] ? @"music.note.list" : @"music.note"
        accessibilityDescription:nil];
    [self addSubview:_cover];
    // NSButton is flipped: the title comes first.
    dnSearchLabel(self, NSMakeRect(text, artist.length ? 4 : 11, width, 17),
        [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium], NSColor.whiteColor).stringValue = title;
    dnSearchLabel(self, NSMakeRect(text, 21, width, 14), [NSFont systemFontOfSize:10.5], dnWhite(.5)).stringValue = artist;
    _playIcon = [[NSImageView alloc] initWithFrame:NSMakeRect(frame.size.width - 27, (height - 14) / 2, 14, 14)];
    _playIcon.image = [NSImage imageWithSystemSymbolName:@"play.fill" accessibilityDescription:nil];
    _playIcon.contentTintColor = dnWhite(.85);
    _playIcon.hidden = YES;
    [self addSubview:_playIcon];
    [self setAccessibilityLabel:artist.length ? [NSString stringWithFormat:@"%@, %@", title, artist] : title];
    self.toolTip = self.accessibilityLabel;
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveAlways | NSTrackingInVisibleRect
        owner:self userInfo:nil]];
    return self;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)acceptsFirstResponder { return NO; }
- (BOOL)needsPanelToBecomeKey { return NO; }
- (NSView *)hitTest:(NSPoint)point { return [super hitTest:point] ? self : nil; }
// Movement only: rows also pass under a resting pointer while the arrow keys scroll.
- (void)mouseMoved:(NSEvent *)event { if (self.onHover) self.onHover(); }
- (void)mouseEntered:(NSEvent *)event {}
- (void)mouseExited:(NSEvent *)event {}
- (void)setChosen:(BOOL)chosen {
    _chosen = chosen;
    self.layer.backgroundColor = dnWhite(chosen ? .11 : 0).CGColor;
    self.playIcon.hidden = !chosen;
    [self setAccessibilitySelected:chosen];
}
@end

@interface DeskodyNotchKind : NSButton
@end
@implementation DeskodyNotchKind
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)acceptsFirstResponder { return NO; }
- (BOOL)needsPanelToBecomeKey { return NO; }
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
@property NSUInteger kind;
@property NSUInteger request;
@property BOOL pending;
@property BOOL failed;
@end

@implementation DeskodyNotchSearch
- (BOOL)isFlipped { return YES; }
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.wantsLayer = YES;
    _query = @"";
    _rows = @[];
    _selected = -1;
    _covers = [NSMutableDictionary new];

    _fieldBackground = [[DeskodyNotchResults alloc] initWithFrame:NSZeroRect];
    _fieldBackground.wantsLayer = YES;
    _fieldBackground.layer.cornerRadius = 10;
    _fieldBackground.layer.backgroundColor = dnWhite(.09).CGColor;
    [self addSubview:_fieldBackground];
    _icon = [[NSImageView alloc] initWithFrame:NSMakeRect(9, 8, 14, 14)];
    _icon.image = [NSImage imageWithSystemSymbolName:@"magnifyingglass" accessibilityDescription:nil];
    _icon.contentTintColor = dnWhite(.5);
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
    _field.textColor = NSColor.whiteColor;
    _field.cell.scrollable = YES;
    _field.cell.wraps = NO;
    _field.delegate = self;
    [_fieldBackground addSubview:_field];

    NSMutableArray *kinds = [NSMutableArray new];
    for (NSInteger i = 0; i < 2; i++) {
        DeskodyNotchKind *button = [[DeskodyNotchKind alloc] initWithFrame:NSZeroRect];
        button.bordered = NO;
        button.wantsLayer = YES;
        button.layer.cornerRadius = 7;
        button.tag = i;
        button.target = self;
        button.action = @selector(kindPressed:);
        [button setAccessibilityRole:NSAccessibilityRadioButtonRole];
        [_fieldBackground addSubview:button];
        [kinds addObject:button];
    }
    _kinds = kinds;

    _messageLabel = dnSearchLabel(self, NSZeroRect, [NSFont systemFontOfSize:11], dnWhite(.55));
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
- (NSView *)hitTest:(NSPoint)point { return self.active ? [super hitTest:point] : nil; }
- (NSString *)text:(NSString *)key { return self.translate ? self.translate(key) : key; }
- (NSString *)message { return self.messageLabel.stringValue; }
- (NSString *)kindName { return self.kind ? @"playlist" : @"track"; }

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
    return dnFieldTop + dnFieldHeight + [self messageHeight]
        + (self.rows.count ? 8 + [self resultsHeight] : 0) + dnBottom;
}
- (void)layoutContents {
    CGFloat width = self.bounds.size.width - dnMargin * 2;
    self.fieldBackground.frame = NSMakeRect(dnMargin, dnFieldTop, width, dnFieldHeight);
    CGFloat right = width - 4;
    for (NSButton *button in self.kinds.reverseObjectEnumerator) {
        CGFloat size = ceil(button.attributedTitle.size.width) + 14;
        button.frame = NSMakeRect(right - size, 4, size, dnFieldHeight - 8);
        right -= size + 2;
    }
    self.field.frame = NSMakeRect(29, 7, MAX(0, right - 35), 17);
    CGFloat y = dnFieldTop + dnFieldHeight;
    self.messageLabel.hidden = !self.message.length;
    if (self.message.length) {
        self.messageLabel.frame = NSMakeRect(dnMargin + 9, y + 8, width - 18, [self messageHeight] - 11);
        y += [self messageHeight];
    }
    self.scroll.hidden = !self.rows.count;
    self.scroll.frame = NSMakeRect(dnMargin, y + 8, width, [self resultsHeight]);
}
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self layoutContents];
}
- (void)changed {
    [self layoutContents];
    if (self.onResize) self.onResize();
}
- (void)updateKinds {
    NSArray *titles = @[@"Şarkılar", @"Listeler"];
    for (NSButton *button in self.kinds) {
        BOOL on = (NSUInteger)button.tag == self.kind;
        NSString *title = [self text:titles[(NSUInteger)button.tag]];
        button.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
            NSFontAttributeName:[NSFont systemFontOfSize:11 weight:NSFontWeightMedium],
            NSForegroundColorAttributeName:dnWhite(on ? 1 : .5),
        }];
        button.layer.backgroundColor = dnWhite(on ? .14 : 0).CGColor;
        [button setAccessibilityLabel:title];
        [button setAccessibilityValue:on ? @1 : @0];
    }
    NSString *placeholder = [[self text:@"{} içinde ara…"] stringByReplacingOccurrencesOfString:@"{}" withString:self.source ?: @""];
    self.field.placeholderAttributedString = [[NSAttributedString alloc] initWithString:placeholder attributes:@{
        NSFontAttributeName:self.field.font, NSForegroundColorAttributeName:dnWhite(.4),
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
- (void)resetForSource:(NSString *)source {
    self.source = source;
    self.kind = 0;
    self.field.stringValue = @"";
    [self updateKinds];
    [self searchNow:NO];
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
            initWithFrame:NSMakeRect(0, index * dnRowHeight, width, dnRowHeight) track:track kind:[self kindName]];
        row.target = self;
        row.action = @selector(rowPressed:);
        row.onHover = ^{
            if (weakSelf.selected != index) [weakSelf selectRow:index scroll:NO];
        };
        [document addSubview:row];
        [rows addObject:row];
    }
    _rows = rows;
    [document setFrameSize:NSMakeSize(width, rows.count * dnRowHeight)];
    [document scrollPoint:NSZeroPoint];
    [self selectRow:rows.count ? 0 : -1 scroll:NO];
    [self applyCovers];
}
- (void)applyCovers {
    for (DeskodyNotchResult *row in self.rows) {
        NSImage *image = self.covers[row.url];
        if (!image || row.cover.image == image) continue;
        row.cover.imageScaling = NSImageScaleProportionallyUpOrDown;
        row.cover.image = image;
    }
}

// Starts a new request for the field's text, or clears the results when it is too short.
- (void)searchNow:(BOOL)now {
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
    self.pending = characters >= 2;
    self.messageLabel.stringValue = @"";
    if (!self.pending) {
        [self.covers removeAllObjects];
        [self showTracks:@[]];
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
    if (self.onSearch) self.onSearch(self.request, [self kindName], self.query);
}
- (void)receive:(NSDictionary *)payload {
    if (!self.active || [payload[@"request"] unsignedIntegerValue] != self.request) return;
    NSString *artwork = dnSearchText(payload[@"artwork"]);
    if (artwork.length) { [self receiveCover:artwork urls:payload[@"urls"]]; return; }
    self.pending = NO;
    [self updateProgress];
    NSString *error = dnSearchText(payload[@"error"]);
    NSArray *tracks = [payload[@"tracks"] isKindOfClass:NSArray.class] ? payload[@"tracks"] : @[];
    [self showTracks:error.length ? @[] : tracks];
    if (error.length) { [self showError:error]; self.failed = YES; return; }
    self.messageLabel.textColor = dnWhite(.55);
    self.messageLabel.stringValue = self.rows.count ? @""
        : [self text:self.kind ? @"Liste bulunamadı. Farklı bir ad dene." : @"Şarkı bulunamadı. Farklı bir ad dene."];
    [self changed];
}
- (void)receiveCover:(NSString *)artwork urls:(id)urls {
    if (![urls isKindOfClass:NSArray.class]) return;
    NSUInteger request = self.request;
    __weak DeskodyNotchSearch *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        CGImageRef decoded = dnCoverImage(artwork);
        if (!decoded) return;
        // Video thumbnails are wide; show their center instead of black bars.
        CGFloat width = CGImageGetWidth(decoded), height = CGImageGetHeight(decoded), side = MIN(width, height);
        CGImageRef square = CGImageCreateWithImageInRect(decoded, CGRectMake((width - side) / 2, (height - side) / 2, side, side));
        CGImageRelease(decoded);
        if (!square) return;
        NSImage *image = [[NSImage alloc] initWithCGImage:square size:NSZeroSize];
        CGImageRelease(square);
        dispatch_async(dispatch_get_main_queue(), ^{
            DeskodyNotchSearch *view = weakSelf;
            if (view.request != request) return;
            // Covers can overtake their results.
            for (id url in urls) if ([url isKindOfClass:NSString.class]) view.covers[url] = image;
            if (!view.pending) [view applyCovers];
        });
    });
}
- (void)showError:(NSString *)error {
    self.messageLabel.textColor = [NSColor colorWithRed:1 green:.66 blue:.55 alpha:1];
    self.messageLabel.stringValue = error;
    self.messageLabel.toolTip = error;
    [self changed];
    NSAccessibilityPostNotificationWithUserInfo(self.window ?: self, NSAccessibilityAnnouncementRequestedNotification,
        @{NSAccessibilityAnnouncementKey: error, NSAccessibilityPriorityKey: @(NSAccessibilityPriorityMedium)});
}

- (void)rowPressed:(DeskodyNotchResult *)row {
    if (self.busy || !self.onPlay) return;
    [self selectRow:(NSInteger)[self.rows indexOfObject:row] scroll:NO];
    self.onPlay(row.url);
}
- (void)chooseKind:(NSUInteger)kind {
    if (kind == self.kind) return;
    self.kind = kind;
    [self updateKinds];
    [self showTracks:@[]];
    [self searchNow:YES];
}
- (void)kindPressed:(NSButton *)button { [self chooseKind:(NSUInteger)button.tag]; }
- (void)controlTextDidChange:(NSNotification *)notification { [self searchNow:NO]; }
- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)command {
    NSInteger count = (NSInteger)self.rows.count;
    if (command == @selector(moveDown:) || command == @selector(moveUp:)) {
        if (count) [self selectRow:(self.selected + (command == @selector(moveDown:) ? 1 : count - 1)) % count scroll:YES];
    } else if (command == @selector(insertNewline:)) {
        // Never start a result that belongs to an earlier query.
        if (self.delay || self.failed) [self searchNow:YES];
        else if (!self.pending && self.selected >= 0) [self rowPressed:(DeskodyNotchResult *)self.rows[(NSUInteger)self.selected]];
    } else if (command == @selector(insertTab:) || command == @selector(insertBacktab:)) {
        [self chooseKind:1 - self.kind];
    } else if (command == @selector(cancelOperation:)) {
        if (self.field.stringValue.length) { self.field.stringValue = @""; [self searchNow:NO]; }
        else if (self.onClose) self.onClose();
    } else return NO;
    return YES;
}
@end
