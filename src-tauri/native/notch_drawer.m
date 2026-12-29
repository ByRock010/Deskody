#import <QuartzCore/QuartzCore.h>
#import "notch_drawer.h"
#import "notch_search.h"

static const CGFloat dnDrawerMargin = 24, dnDrawerTop = 9, dnDrawerBottom = 12;
static const CGFloat dnSongHeight = 36, dnWordsHeight = 184;

static NSString *dnDrawerText(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
static NSColor *dnDrawerWhite(CGFloat alpha) { return [NSColor colorWithWhite:1 alpha:alpha]; }
static NSTextField *dnDrawerLabel(NSView *parent, NSRect frame, CGFloat size, NSFontWeight weight, CGFloat alpha) {
    NSTextField *label = [NSTextField labelWithString:@""];
    label.frame = frame;
    label.font = [NSFont systemFontOfSize:size weight:weight];
    label.textColor = dnDrawerWhite(alpha);
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    [parent addSubview:label];
    return label;
}

@interface DeskodyNotchPage : NSView
@end
@implementation DeskodyNotchPage
- (BOOL)isFlipped { return YES; }
@end

// One song that follows. It is information, not a control.
@interface DeskodyNotchSong : DeskodyNotchPage
@property(copy) NSString *url;
@property(strong) NSImageView *cover;
@end
@implementation DeskodyNotchSong
- (instancetype)initWithFrame:(NSRect)frame song:(NSDictionary *)song {
    if (!(self = [super initWithFrame:frame])) return nil;
    _url = [dnDrawerText(song[@"url"]) copy];
    NSString *title = dnDrawerText(song[@"title"]), *artist = dnDrawerText(song[@"artist"]);
    _cover = [[NSImageView alloc] initWithFrame:NSMakeRect(0, (frame.size.height - 28) / 2, 28, 28)];
    _cover.wantsLayer = YES;
    _cover.layer.cornerRadius = 5;
    _cover.layer.masksToBounds = YES;
    _cover.layer.backgroundColor = dnDrawerWhite(.08).CGColor;
    _cover.contentTintColor = dnDrawerWhite(.4);
    _cover.image = [NSImage imageWithSystemSymbolName:@"music.note" accessibilityDescription:nil];
    [self addSubview:_cover];
    CGFloat width = frame.size.width - 38 - 6;
    dnDrawerLabel(self, NSMakeRect(38, artist.length ? 2 : 9, width, 17), 12.5, NSFontWeightMedium, 1).stringValue = title;
    dnDrawerLabel(self, NSMakeRect(38, 19, width, 14), 10.5, NSFontWeightRegular, .5).stringValue = artist;
    self.toolTip = artist.length ? [NSString stringWithFormat:@"%@, %@", title, artist] : title;
    [self setAccessibilityElement:YES];
    [self setAccessibilityRole:NSAccessibilityStaticTextRole];
    [self setAccessibilityLabel:self.toolTip];
    [self setAccessibilityChildren:@[]];
    return self;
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
    _line.backgroundColor = dnDrawerWhite(.1).CGColor;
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
    _words = dnDrawerLabel(_scroll.documentView, NSZeroRect, 13, NSFontWeightMedium, .85);
    _words.lineBreakMode = NSLineBreakByWordWrapping;
    _words.maximumNumberOfLines = 0;
    _sourceLabel = dnDrawerLabel(_scroll.documentView, NSZeroRect, 10, NSFontWeightRegular, .4);
    return self;
}
- (NSString *)text:(NSString *)key { return self.translate ? self.translate(key) : key; }
- (NSString *)message { return self.messageLabel.stringValue; }
- (CGFloat)width { return self.bounds.size.width - dnDrawerMargin * 2; }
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
    self.line.frame = CGRectMake(dnDrawerMargin, 0, width, .5);
    [CATransaction commit];
    self.messageLabel.hidden = !self.message.length;
    self.messageLabel.frame = NSMakeRect(dnDrawerMargin, dnDrawerTop, width, [self messageHeight]);
    self.scroll.hidden = self.message.length > 0;
    self.scroll.frame = NSMakeRect(dnDrawerMargin, dnDrawerTop, width, self.message.length ? 0 : [self contentHeight]);
}
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self layoutContents];
}
- (void)changed {
    [self layoutContents];
    if (self.onResize) self.onResize();
}
- (void)clear {
    for (NSView *row in self.rows) [row removeFromSuperview];
    _rows = @[];
    self.words.stringValue = self.sourceLabel.stringValue = self.messageLabel.stringValue = @"";
    [self.scroll.documentView setFrameSize:NSMakeSize([self width], 0)];
}
- (void)showMessage:(NSString *)message error:(BOOL)error {
    [self clear];
    self.messageLabel.textColor = error ? [NSColor colorWithRed:1 green:.66 blue:.55 alpha:1] : dnDrawerWhite(.55);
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
    if (turned || ![kind isEqual:@"upcoming"]) [self showMessage:[self text:@"Yükleniyor…"] error:NO];
    [self reload];
}
- (void)reload {
    if (!self.kind) return;
    self.request++;
    if (self.onRequest) self.onRequest(self.request, self.kind);
}
- (void)closeAnimated:(BOOL)animated {
    if (!self.kind) return;
    self.request++;
    self.kind = self.song = nil;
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
    self.words.frame = NSMakeRect(0, 0, width, height);
    self.sourceLabel.stringValue = source;
    self.sourceLabel.frame = NSMakeRect(0, height + 10, width, 14);
    [self.scroll.documentView setFrameSize:NSMakeSize([self width], height + (source.length ? 28 : 4))];
    [self.scroll.documentView scrollPoint:NSZeroPoint];
    [self changed];
}
- (void)showSongs:(NSArray *)songs {
    NSMutableArray *rows = [NSMutableArray new];
    [self clear];
    for (NSDictionary *song in songs) {
        if (![song isKindOfClass:NSDictionary.class] || !dnDrawerText(song[@"title"]).length) continue;
        DeskodyNotchSong *row = [[DeskodyNotchSong alloc] initWithFrame:NSMakeRect(0, rows.count * dnSongHeight, [self width], dnSongHeight) song:song];
        [self.scroll.documentView addSubview:row];
        [rows addObject:row];
    }
    if (!rows.count) { [self showMessage:[self text:@"Sırada başka şarkı yok."] error:NO]; return; }
    _rows = rows;
    [self.scroll.documentView setFrameSize:NSMakeSize([self width], rows.count * dnSongHeight)];
    [self.scroll.documentView scrollPoint:NSZeroPoint];
    [self applyCovers];
    [self changed];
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
@end
