#pragma once
#import <Cocoa/Cocoa.h>

// What the notch and the menu-bar panel have in common, besides the views themselves.

// White on dark, black on light. The notch is always dark.
NSColor *dnInk(CGFloat alpha);
NSColor *dnErrorInk(void);
// Opaque, for a row that is dragged over others.
NSColor *dnLiftedInk(void);
// For a layer of `view`: layers do not follow the appearance by themselves.
CGColorRef dnLayerInk(NSView *view, NSColor *color);

// Decodes a bounded artwork data URI off the main thread.
CGImageRef dnCoverImage(NSString *artwork) CF_RETURNS_RETAINED;
// The same cover for a row. Wide video thumbnails show their center instead of black bars.
NSImage *dnSquareCover(NSString *artwork);

// Takes the keyboard without activating the application or leaving the current Space.
@interface DeskodyNotchPanel : NSPanel
@property BOOL acceptsKeyboard;
@end
