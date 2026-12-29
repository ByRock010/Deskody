#pragma once
#import <Cocoa/Cocoa.h>

// Opens below the player: the songs that follow, or the words of the current one. It only
// shows what it is given; the host decides when it is open and sends its questions.
@interface DeskodyNotchDrawer : NSView
@property(copy) NSString *(^translate)(NSString *key);
// `kind` is "upcoming" or "lyrics". Answers carry the same request number.
@property(copy) void (^onRequest)(NSUInteger request, NSString *kind);
@property(copy) void (^onResize)(void);
// Nil while closed.
@property(readonly, copy) NSString *kind;
@property(readonly) CGFloat desiredHeight;
@property(readonly, strong) NSArray<NSView *> *rows;
@property(readonly, strong) NSTextField *words;
@property(readonly) NSString *message;
// Asks only when the kind or the song changed. The song may be any text that identifies it.
- (void)open:(NSString *)kind song:(NSString *)song;
// Animated, the content stays while the notch shrinks over it.
- (void)closeAnimated:(BOOL)animated;
// Reads the same content again, for example after music was added to the queue.
- (void)reload;
// {request, upcoming}, {request, lyrics: {text, source}} or {request, error},
// and {request, urls, artwork} for each cover.
- (void)receive:(NSDictionary *)payload;
@end
