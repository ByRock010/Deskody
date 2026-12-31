#pragma once
#import <Cocoa/Cocoa.h>

// Covers of suggested songs beside the current title. The first ones are visible, the others
// by scrolling sideways. The host places the view, names the song under the pointer and runs
// every command.
@interface DeskodyNotchSuggestions : NSView
@property(copy) NSString *(^translate)(NSString *key);
// Answers carry the same request number.
@property(copy) void (^onRequest)(NSUInteger request);
// Each song is {kind, title, artist, url}. NO when another command is still running.
@property(copy) BOOL (^onPlay)(NSDictionary *song);
@property(copy) void (^onQueue)(NSDictionary *song);
// Other songs, or another one under the pointer.
@property(copy) void (^onChange)(void);
// A menu is open: the notch must stay open.
@property(readonly) BOOL holding;
@property(copy) void (^onRelease)(void);
// The player can add music after its current track.
@property BOOL canQueue;
// While inactive the view is transparent to the mouse, also during a fade.
@property(nonatomic) BOOL active;
// The song under the pointer.
@property(readonly, copy) NSDictionary *pointed;
@property(readonly, strong) NSArray<NSView *> *covers;
@property(readonly, strong) NSScrollView *scroll;
// Reads the player's suggestions when there are none yet or, unless `inUse`, when they are old.
// Nil hides them.
- (void)offerFor:(NSString *)player inUse:(BOOL)inUse;
// How much of the free room the covers take: three to five of them, fewer if there are no more.
- (CGFloat)widthIn:(CGFloat)room;
// The notch opens: shows the newest suggestions from the first one.
- (void)begin;
// The reply to onPlay.
- (void)finishPlay;
// {request, songs} or {request, failed}, and {request, urls, artwork} for each cover.
- (void)receive:(NSDictionary *)payload;
@end
