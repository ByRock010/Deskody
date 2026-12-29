#pragma once
#import <Cocoa/Cocoa.h>

// Decodes a bounded artwork data URI off the main thread. Implemented in notch.m.
CGImageRef dnCoverImage(NSString *artwork) CF_RETURNS_RETAINED;
// The same cover for a row. Wide video thumbnails show their center instead of black bars.
NSImage *dnSquareCover(NSString *artwork);

// Search field, result kinds and results. Without a query it lists the music the user
// picked before and their favourites. It also lets the user choose the playlist a song is
// saved to, or shows the user's library; the field then filters those. The host owns the
// panel, its keyboard focus and every command; this view only reports what the user asked for.
@interface DeskodyNotchSearch : NSView <NSTextFieldDelegate>
@property(copy) NSString *(^translate)(NSString *key);
@property(copy) void (^onSearch)(NSUInteger request, NSString *kind, NSString *query);
// Each item is {kind, title, artist, url}, as search.rs returns it.
@property(copy) void (^onPlay)(NSDictionary *item);
// NO when another command is still running.
@property(copy) BOOL (^onQueue)(NSDictionary *item);
@property(copy) void (^onFavorite)(NSDictionary *item, BOOL favorite);
@property(copy) void (^onClearRecents)(void);
// Asks for the playlists of `song`, then saves it to one of them ({id, title}).
@property(copy) void (^onPlaylists)(NSUInteger request);
@property(copy) void (^onSave)(NSDictionary *playlist);
// Asks for the playlists and albums in the user's library.
@property(copy) void (^onCollection)(NSUInteger request);
@property(copy) void (^onClose)(void);
@property(copy) void (^onResize)(void);
// While inactive the view is transparent to the mouse, also during its fade.
@property(nonatomic) BOOL active;
// A chosen result is starting.
@property(nonatomic) BOOL busy;
// {recents, favorites}, newest first.
@property(nonatomic, copy) NSDictionary *library;
// The player can add music after its current track.
@property(nonatomic) BOOL canQueue;
// The library is shown, not the search.
@property(readonly) BOOL browsing;
@property(readonly) CGFloat desiredHeight;
@property(readonly, strong) NSTextField *field;
@property(readonly, strong) NSArray<NSButton *> *rows;
@property(readonly, strong) NSArray<NSButton *> *kinds;
@property(readonly, strong) NSArray<NSButton *> *lists;
@property(readonly, strong) NSButton *clear;
@property(readonly) NSInteger selected;
@property(readonly) NSString *message;
- (void)resetForSource:(NSString *)source;
// Chooses a playlist for a song instead of searching.
- (void)resetForSource:(NSString *)source song:(NSString *)song;
// Shows the user's library instead of searching.
- (void)resetForCollectionOf:(NSString *)source;
// {request, tracks}, {request, playlists}, {request, collection} or {request, error},
// and {request, urls, artwork} for each cover.
- (void)receive:(NSDictionary *)payload;
- (void)showError:(NSString *)error;
// The reply to onQueue, onFavorite and onClearRecents.
- (void)finishCommand:(NSString *)error;
@end
