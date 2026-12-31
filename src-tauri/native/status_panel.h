#pragma once
#import "notch_shared.h"

// A panel below a status item that opens and closes like a menu. Unlike NSMenu it takes text
// and drags. It never activates the application, so the user stays in the current Space.
@interface DeskodyStatusPanel : NSObject
@property(readonly, strong) DeskodyNotchPanel *panel;
@property(readonly) BOOL visible;
@property(copy) void (^onOpen)(void);
@property(copy) void (^onClose)(void);
// A drag or a context menu: nothing closes the panel meanwhile.
@property(copy) BOOL (^holding)(void);
// YES when the key was used.
@property(copy) BOOL (^onKey)(NSEvent *event);
// The content is flipped and as wide as the panel. It scrolls when the screen is too low for it.
- (instancetype)initWithStatusItem:(NSStatusItem *)item content:(NSView *)content;
- (void)toggle;
- (void)show;
- (void)hide;
// Follows the content's size; the upper edge stays below the menu bar.
- (void)layout;
// The user let go of what was held.
- (void)released;
- (void)destroy;
@end
