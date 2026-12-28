#pragma once
#import <Cocoa/Cocoa.h>

// Flow control and the user's rules, each with a switch. The host owns every command;
// this view only reports what the user switched and shows what it is given.
@interface DeskodyNotchRules : NSView
@property(copy) NSString *(^translate)(NSString *key);
// The rule's ID, or an empty string for flow control itself.
@property(copy) void (^onToggle)(NSString *rule, BOOL enabled);
// Opens the main window, where rules are edited.
@property(copy) void (^onOpen)(void);
// While inactive the view is transparent to the mouse, also during its fade.
@property(nonatomic) BOOL active;
@property(readonly) CGFloat desiredHeight;
@property(readonly, strong) NSButton *flow;
@property(readonly, strong) NSArray<NSButton *> *rows;
@property(readonly, strong) NSButton *open;
@property(readonly) NSString *message;
// `waiting` holds switches the service has not confirmed yet: {rule ID: on}.
- (void)showSnapshot:(NSDictionary *)snapshot waiting:(NSDictionary<NSString *, NSNumber *> *)waiting error:(NSString *)error;
- (void)scrollToTop;
@end
