#pragma once
#import <Cocoa/Cocoa.h>

// Decodes a bounded artwork data URI off the main thread. Implemented in notch.m.
CGImageRef dnCoverImage(NSString *artwork) CF_RETURNS_RETAINED;

// Search field, song/playlist switch and results. The host owns the panel, its keyboard
// focus and every command; this view only reports what the user asked for.
@interface DeskodyNotchSearch : NSView <NSTextFieldDelegate>
@property(copy) NSString *(^translate)(NSString *key);
@property(copy) void (^onSearch)(NSUInteger request, NSString *kind, NSString *query);
@property(copy) void (^onPlay)(NSString *url);
@property(copy) void (^onClose)(void);
@property(copy) void (^onResize)(void);
// While inactive the view is transparent to the mouse, also during its fade.
@property(nonatomic) BOOL active;
// A chosen result is starting.
@property(nonatomic) BOOL busy;
@property(readonly) CGFloat desiredHeight;
@property(readonly, strong) NSTextField *field;
@property(readonly, strong) NSArray<NSButton *> *rows;
@property(readonly, strong) NSArray<NSButton *> *kinds;
@property(readonly) NSInteger selected;
@property(readonly) NSString *message;
- (void)resetForSource:(NSString *)source;
// {request, tracks} or {request, error}, and {request, urls, artwork} for each cover.
- (void)receive:(NSDictionary *)payload;
- (void)showError:(NSString *)error;
@end
