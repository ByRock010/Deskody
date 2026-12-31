#pragma once
#import <Cocoa/Cocoa.h>

// Opens below the player: the songs that follow, or the words of the current one. The songs
// can be played, reordered and removed. The host decides when it is open and sends its
// questions and changes.
@interface DeskodyNotchDrawer : NSView
@property(copy) NSString *(^translate)(NSString *key);
// `kind` is "upcoming" or "lyrics". Answers carry the same request number.
@property(copy) void (^onRequest)(NSUInteger request, NSString *kind);
// Changes the song at `entry`: {kind: "play" | "move" | "remove", after?}. NO when another
// command is still running. The list shows the change at once, until finishEdit:.
@property(copy) BOOL (^onEdit)(NSString *entry, NSDictionary *edit);
@property(copy) void (^onResize)(void);
// A song is being dragged or its menu is open: the notch must stay open.
@property(readonly) BOOL holding;
@property(copy) void (^onRelease)(void);
// Nil while closed.
@property(readonly, copy) NSString *kind;
@property(readonly) CGFloat desiredHeight;
// Only says that the content is on its way.
@property(readonly) BOOL loading;
@property(readonly, strong) NSArray<NSView *> *rows;
@property(readonly, strong) NSTextField *words;
@property(readonly) NSString *message;
// Asks only when the kind or the song changed. The song may be any text that identifies it.
- (void)open:(NSString *)kind song:(NSString *)song;
// Animated, the content stays while the notch shrinks over it.
- (void)closeAnimated:(BOOL)animated;
// Reads the same content again, for example after music was added to the queue.
- (void)reload;
// The reply to onEdit. A refused change returns to the earlier order; both read the queue again.
- (void)finishEdit:(BOOL)succeeded;
// Puts a dragged song back.
- (void)cancelDrag;
// {request, upcoming}, {request, lyrics: {text, source}} or {request, error},
// and {request, urls, artwork} for each cover.
- (void)receive:(NSDictionary *)payload;
@end
