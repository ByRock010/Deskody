#import <QuartzCore/QuartzCore.h>
#import "notch_rules.h"
#import "rules.h"

static const CGFloat dnRulesMargin = 20, dnFlowTop = 4, dnFlowHeight = 40;
static const CGFloat dnRulesHeading = 25, dnRuleHeight = 36, dnRulesBottom = 10;

static NSString *dnRuleText(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
static NSColor *dnRuleWhite(CGFloat alpha) { return [NSColor colorWithWhite:1 alpha:alpha]; }
static NSTextField *dnRuleLabel(NSView *parent, CGFloat size, NSFontWeight weight, CGFloat alpha) {
    NSTextField *label = [NSTextField labelWithString:@""];
    label.font = [NSFont systemFontOfSize:size weight:weight];
    label.textColor = dnRuleWhite(alpha);
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    [parent addSubview:label];
    return label;
}

@interface DeskodyNotchRulesList : NSView
@end
@implementation DeskodyNotchRulesList
- (BOOL)isFlipped { return YES; }
@end

// The whole row is the target; its switch only shows the state.
@interface DeskodyNotchRule : NSButton
@property(copy) NSString *rule;
@property(strong) NSImageView *symbol;
@property(strong) NSTextField *name;
@property(strong) NSTextField *detail;
@property(strong) NSSwitch *toggle;
@end
@implementation DeskodyNotchRule
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.bordered = NO;
    self.title = @"";
    self.wantsLayer = YES;
    self.layer.cornerRadius = 9;
    _rule = @"";
    CGFloat height = frame.size.height;
    _symbol = [[NSImageView alloc] initWithFrame:NSMakeRect(9, (height - 20) / 2, 20, 20)];
    _symbol.imageScaling = NSImageScaleProportionallyUpOrDown;
    [self addSubview:_symbol];
    _toggle = [[NSSwitch alloc] initWithFrame:NSZeroRect];
    _toggle.controlSize = NSControlSizeMini;
    [_toggle setAccessibilityElement:NO];
    [_toggle sizeToFit];
    NSSize size = _toggle.frame.size;
    // Recent macOS versions draw the 36-point switch inside a wider transparent frame.
    CGFloat inset = MAX(0, (size.width - 36) / 2);
    [_toggle setFrameOrigin:NSMakePoint(frame.size.width - size.width - 8 + inset, (height - size.height) / 2)];
    [self addSubview:_toggle];
    // NSButton is flipped: the name comes first.
    CGFloat width = NSMinX(_toggle.frame) - 38 - 10, top = (height - 32) / 2;
    _name = dnRuleLabel(self, 12.5, NSFontWeightMedium, 1);
    _name.frame = NSMakeRect(38, top, width, 17);
    _detail = dnRuleLabel(self, 10.5, NSFontWeightRegular, .5);
    _detail.frame = NSMakeRect(38, top + 17, width, 14);
    [self setAccessibilityRole:NSAccessibilityCheckBoxRole];
    [self setAccessibilitySubrole:NSAccessibilitySwitchSubrole];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect owner:self userInfo:nil]];
    return self;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)acceptsFirstResponder { return NO; }
- (BOOL)needsPanelToBecomeKey { return NO; }
- (NSView *)hitTest:(NSPoint)point { return [super hitTest:point] ? self : nil; }
- (void)mouseEntered:(NSEvent *)event { [self setPointed:YES]; }
- (void)mouseExited:(NSEvent *)event { [self setPointed:NO]; }
- (void)setPointed:(BOOL)pointed { self.layer.backgroundColor = dnRuleWhite(pointed ? .08 : 0).CGColor; }
- (void)showName:(NSString *)name detail:(NSString *)detail symbol:(NSString *)symbol on:(BOOL)on lit:(BOOL)lit {
    self.name.stringValue = name;
    self.detail.stringValue = detail;
    self.symbol.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    self.symbol.contentTintColor = dnRuleWhite(lit ? 1 : .5);
    NSControlStateValue state = on ? NSControlStateValueOn : NSControlStateValueOff;
    if (self.toggle.state != state) {
        BOOL still = !self.window || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
        (still ? self.toggle : self.toggle.animator).state = state;
    }
    self.toolTip = detail.length ? [NSString stringWithFormat:@"%@\n%@", name, detail] : name;
    [self setAccessibilityLabel:detail.length ? [NSString stringWithFormat:@"%@, %@", name, detail] : name];
    [self setAccessibilityValue:on ? @1 : @0];
}
@end

// Text with an arrow, as wide as it needs to be.
@interface DeskodyNotchRulesLink : NSButton
@property(strong) NSTextField *label;
@property(strong) NSImageView *arrow;
@end
@implementation DeskodyNotchRulesLink
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.bordered = NO;
    self.title = @"";
    self.wantsLayer = YES;
    self.layer.cornerRadius = 7;
    _label = dnRuleLabel(self, 11, NSFontWeightMedium, .75);
    _arrow = [[NSImageView alloc] initWithFrame:NSZeroRect];
    _arrow.image = [[NSImage imageWithSystemSymbolName:@"arrow.up.right" accessibilityDescription:nil]
        imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:9 weight:NSFontWeightSemibold]];
    _arrow.contentTintColor = dnRuleWhite(.75);
    [self addSubview:_arrow];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect owner:self userInfo:nil]];
    return self;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)acceptsFirstResponder { return NO; }
- (BOOL)needsPanelToBecomeKey { return NO; }
- (NSView *)hitTest:(NSPoint)point { return [super hitTest:point] ? self : nil; }
- (void)mouseEntered:(NSEvent *)event { [self setPointed:YES]; }
- (void)mouseExited:(NSEvent *)event { [self setPointed:NO]; }
- (void)setPointed:(BOOL)pointed { self.layer.backgroundColor = dnRuleWhite(pointed ? .1 : 0).CGColor; }
// The arrow ends at `right`; the hover shape surrounds the content evenly.
- (void)showText:(NSString *)text right:(CGFloat)right top:(CGFloat)top {
    self.label.stringValue = text;
    [self setAccessibilityLabel:text];
    // The label's intrinsic width leaves out its own margins and would shorten the text.
    CGFloat width = ceil([text sizeWithAttributes:@{NSFontAttributeName:self.label.font}].width) + 5;
    NSSize arrow = self.arrow.image.size;
    self.label.frame = NSMakeRect(6, 3, width, 15);
    self.arrow.frame = NSMakeRect(6 + width + 1, (21 - arrow.height) / 2, arrow.width, arrow.height);
    CGFloat total = NSMaxX(self.arrow.frame) + 8;
    self.frame = NSMakeRect(right + 8 - total, top, total, 21);
}
@end

@interface DeskodyNotchRules ()
@property(strong) NSTextField *heading;
@property(strong) NSTextField *messageLabel;
@property(strong) NSScrollView *scroll;
@end
@implementation DeskodyNotchRules
- (BOOL)isFlipped { return YES; }
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.wantsLayer = YES;
    _rows = @[];
    _heading = dnRuleLabel(self, 11, NSFontWeightMedium, .5);
    _open = [[DeskodyNotchRulesLink alloc] initWithFrame:NSZeroRect];
    _open.target = self;
    _open.action = @selector(openPressed:);
    [self addSubview:_open];
    _messageLabel = dnRuleLabel(self, 11, NSFontWeightRegular, .55);
    _messageLabel.lineBreakMode = NSLineBreakByWordWrapping;
    _messageLabel.maximumNumberOfLines = 2;
    _messageLabel.cell.truncatesLastVisibleLine = YES;
    _scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _scroll.drawsBackground = NO;
    _scroll.hasVerticalScroller = YES;
    _scroll.scrollerStyle = NSScrollerStyleOverlay;
    _scroll.automaticallyAdjustsContentInsets = NO;
    _scroll.documentView = [[DeskodyNotchRulesList alloc] initWithFrame:NSZeroRect];
    [self addSubview:_scroll];
    return self;
}
- (NSView *)hitTest:(NSPoint)point { return self.active ? [super hitTest:point] : nil; }
- (NSString *)text:(NSString *)key { return self.translate ? self.translate(key) : key; }
- (NSString *)message { return self.messageLabel.stringValue; }
- (CGFloat)width { return self.bounds.size.width - dnRulesMargin * 2; }
- (void)setActive:(BOOL)active {
    _active = active;
    // A row leaving under the pointer gets no exit event.
    if (!active) [(DeskodyNotchRulesLink *)self.open setPointed:NO];
    if (!active) for (DeskodyNotchRule *row in [self.rows arrayByAddingObjectsFromArray:self.flow ? @[self.flow] : @[]]) [row setPointed:NO];
}
- (CGFloat)listHeight {
    // Half a row stays visible below the fold as the cue to scroll.
    return MIN(self.rows.count, self.message.length ? 3.5 : 4.5) * dnRuleHeight;
}
- (CGFloat)messageHeight {
    if (!self.message.length) return 0;
    return 8 + MIN(30, ceil([self.messageLabel.cell cellSizeForBounds:NSMakeRect(0, 0, [self width] - 18, 100)].height));
}
- (CGFloat)desiredHeight {
    return dnFlowTop + dnFlowHeight + dnRulesHeading + [self listHeight] + [self messageHeight] + dnRulesBottom;
}
- (void)layoutContents {
    CGFloat width = [self width], y = dnFlowTop + dnFlowHeight;
    [(DeskodyNotchRulesLink *)self.open showText:[self text:@"Deskody’yi aç"] right:dnRulesMargin + width - 8 top:y + 3];
    self.heading.frame = NSMakeRect(dnRulesMargin + 8, y + 6, NSMinX(self.open.frame) - dnRulesMargin - 16, 15);
    y += dnRulesHeading;
    self.messageLabel.hidden = !self.message.length;
    if (self.message.length) {
        self.messageLabel.frame = NSMakeRect(dnRulesMargin + 8, y + 2, width - 18, [self messageHeight] - 8);
        y += [self messageHeight];
    }
    self.scroll.hidden = !self.rows.count;
    self.scroll.frame = NSMakeRect(dnRulesMargin, y, width, [self listHeight]);
}
- (void)setFrameSize:(NSSize)size {
    BOOL resized = size.width != self.frame.size.width;
    [super setFrameSize:size];
    // Rows are as wide as the view; the next snapshot builds them again.
    if (resized) { [self.flow removeFromSuperview]; _flow = nil; [self removeRows]; }
    [self layoutContents];
}
- (void)removeRows {
    for (NSView *row in self.rows) [row removeFromSuperview];
    _rows = @[];
}
- (DeskodyNotchRule *)rowIn:(NSView *)parent frame:(NSRect)frame rule:(NSString *)rule {
    DeskodyNotchRule *row = [[DeskodyNotchRule alloc] initWithFrame:frame];
    row.rule = rule;
    row.target = self;
    row.action = @selector(rowPressed:);
    [parent addSubview:row];
    return row;
}
- (void)scrollToTop { [self.scroll.documentView scrollPoint:NSZeroPoint]; }
- (void)showSnapshot:(NSDictionary *)snapshot waiting:(NSDictionary<NSString *, NSNumber *> *)waiting error:(NSString *)error {
    NSDictionary *settings = snapshot[@"settings"] ?: @{}, *status = snapshot[@"status"] ?: @{};
    NSArray<NSDictionary *> *rules = deskodySortedRules(settings);
    NSMutableArray<NSString *> *identifiers = [NSMutableArray new];
    for (NSDictionary *rule in rules) [identifiers addObject:dnRuleText(rule[@"id"])];
    if (![[self.rows valueForKey:@"rule"] isEqual:identifiers]) {
        [self removeRows];
        NSView *list = self.scroll.documentView;
        NSMutableArray *rows = [NSMutableArray new];
        for (NSString *identifier in identifiers)
            [rows addObject:[self rowIn:list frame:NSMakeRect(0, rows.count * dnRuleHeight, [self width], dnRuleHeight) rule:identifier]];
        _rows = rows;
        [list setFrameSize:NSMakeSize([self width], rows.count * dnRuleHeight)];
    }
    if (!self.flow) _flow = [self rowIn:self frame:NSMakeRect(dnRulesMargin, dnFlowTop, [self width], dnFlowHeight) rule:@""];

    BOOL enabled = [(waiting[@""] ?: settings[@"enabled"]) boolValue];
    NSString *app = dnRuleText(status[@"context"][@"app"]);
    NSString *context = !enabled ? [self text:@"Kapalı · Müzik sende"]
        : [status[@"mediaInterrupted"] boolValue] ? [self text:dnRuleText(status[@"decision"])]
        : app.length ? app : [self text:@"Bağlam bekleniyor"];
    [(DeskodyNotchRule *)self.flow showName:[self text:@"Akış kontrolü"] detail:context
        symbol:enabled ? @"waveform.circle.fill" : @"waveform.circle" on:enabled lit:enabled];
    NSUInteger count = 0;
    for (NSUInteger i = 0; i < rules.count; i++) {
        NSDictionary *rule = rules[i];
        NSString *identifier = identifiers[i];
        BOOL on = [(waiting[identifier] ?: rule[@"enabled"]) boolValue];
        BOOL current = enabled && on && [status[@"activeRule"] isEqual:identifier];
        NSString *detail = [current ? [self text:@"Şu anda · "] : @"" stringByAppendingString:deskodyMatcherName(rule[@"matcher"])];
        count += on;
        [(DeskodyNotchRule *)self.rows[i] showName:dnRuleText(rule[@"name"]) detail:detail
            symbol:[rule[@"action"][@"kind"] isEqual:@"pause"] ? @"pause.circle" : @"headphones" on:on lit:current];
    }
    NSString *total = rules.count
        ? [NSString stringWithFormat:[self text:@"%lu / %lu açık"], (unsigned long)count, (unsigned long)rules.count] : @"";
    self.heading.stringValue = [@[[self text:@"Kurallar"], total] componentsJoinedByString:total.length ? @" · " : @""];
    self.messageLabel.stringValue = error.length ? error : rules.count ? @"" : [self text:@"İlk kuralını Deskody’de oluştur."];
    self.messageLabel.textColor = error.length ? [NSColor colorWithRed:1 green:.66 blue:.55 alpha:1] : dnRuleWhite(.55);
    self.messageLabel.toolTip = self.message;
    [self layoutContents];
}
- (void)openPressed:(NSButton *)button { if (self.onOpen) self.onOpen(); }
- (void)rowPressed:(DeskodyNotchRule *)row {
    if (self.onToggle) self.onToggle(row.rule, row.toggle.state != NSControlStateValueOn);
}
@end
