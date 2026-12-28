#pragma once
#import <Foundation/Foundation.h>

// Shared by the native menu and the notch, so both list the same rules in the same order.

// Pause rules first, then by priority.
static inline NSArray<NSDictionary *> *deskodySortedRules(NSDictionary *settings) {
    NSArray *rules = [settings[@"rules"] isKindOfClass:NSArray.class] ? settings[@"rules"] : @[];
    return [rules sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        BOOL ap = [a[@"action"][@"kind"] isEqual:@"pause"], bp = [b[@"action"][@"kind"] isEqual:@"pause"];
        if (ap != bp) return ap ? NSOrderedAscending : NSOrderedDescending;
        return [b[@"priority"] compare:a[@"priority"]];
    }];
}
// What the rule applies to: application names, a site or a document.
static inline NSString *deskodyMatcherName(NSDictionary *matcher) {
    id value = matcher[@"value"];
    if ([value isKindOfClass:NSString.class]) return value;
    if (![value isKindOfClass:NSArray.class]) return @"";
    NSMutableArray *names = [NSMutableArray new];
    for (NSDictionary *app in value) [names addObject:[app[@"name"] isKindOfClass:NSString.class] ? app[@"name"] : @""];
    return [names componentsJoinedByString:@", "];
}
