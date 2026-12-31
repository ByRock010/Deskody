#import "../src-tauri/native/notch_shared.m"
#import "../src-tauri/native/notch_search.m"
#import "../src-tauri/native/notch_drawer.m"
#import "../src-tauri/native/notch_suggestions.m"
#import "../src-tauri/native/status_panel.m"
#import "../src-tauri/native/menu.m"
static void require(BOOL ok, NSString *message) {
    if (!ok) { fprintf(stderr, "FAIL: %s\n", message.UTF8String); exit(1); }
    printf("PASS: %s\n", message.UTF8String); fflush(stdout);
}
static NSMutableDictionary *fixture;
static BOOL failNext;
static NSDictionary *lastTransport;
// Every command and question except "observe", as {name, payload, enabled}.
static NSMutableArray<NSDictionary *> *sent;
static void publishFixture(void) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:fixture options:0 error:nil];
    deskody_menu_snapshot([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding].UTF8String);
}
static id object(const char *payload) {
    return [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:payload length:strlen(payload)] options:0 error:nil];
}
static void action(const char *name, const char *rid, bool enabled) {
    NSString *command = [NSString stringWithUTF8String:name];
    if ([command isEqual:@"observe"]) return;
    [sent addObject:@{@"name":command, @"payload":object(rid) ?: [NSString stringWithUTF8String:rid], @"enabled":@(enabled)}];
    // Answered separately, or not at all.
    if ([@[@"refresh", @"open", @"quit", @"update", @"search", @"collection", @"playlists", @"upcoming", @"lyrics", @"suggestions"] containsObject:command]) return;
    BOOL failure = failNext; failNext = NO;
    NSMutableDictionary *player = fixture[@"status"][@"player"];
    if (!failure) {
        if ([command isEqual:@"notch"]) fixture[@"settings"][@"notchEnabled"] = @(enabled);
        if ([command isEqual:@"enabled"]) fixture[@"settings"][@"enabled"] = @(enabled);
        if ([command isEqual:@"rule"]) {
            for (NSMutableDictionary *rule in fixture[@"settings"][@"rules"])
                if ([rule[@"id"] isEqual:[NSString stringWithUTF8String:rid]]) rule[@"enabled"] = @(enabled);
        }
        if ([command isEqual:@"transport"]) {
            lastTransport = object(rid);
            NSDictionary *transport = lastTransport[@"action"];
            if ([transport[@"kind"] isEqual:@"seek"]) player[@"position"] = transport[@"position"];
            if ([transport[@"kind"] isEqual:@"repeat"]) player[@"repeat"] = transport[@"mode"];
            if ([transport[@"kind"] isEqual:@"shuffle"]) player[@"shuffle"] = transport[@"on"];
        }
        if ([command isEqual:@"like"]) player[@"liked"] = object(rid)[@"liked"];
        if ([command isEqual:@"pause"]) player[@"playing"] = @NO;
    }
    // The worker answers on another thread.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC), dispatch_get_global_queue(QOS_CLASS_DEFAULT,0), ^{
        if (!failure) publishFixture();
        deskody_menu_result(failure ? "Test: kayıt başarısız" : NULL);
    });
}
static NSString *coverFixture(CGFloat hue) {
    NSImage *image = [NSImage imageWithSize:NSMakeSize(120, 120) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithHue:hue saturation:.7 brightness:.35 alpha:1]
            endingColor:[NSColor colorWithHue:hue + .08 saturation:.6 brightness:.95 alpha:1]] drawInRect:rect angle:60];
        return YES;
    }];
    NSBitmapImageRep *bitmap = [NSBitmapImageRep imageRepWithData:image.TIFFRepresentation];
    return [@"data:image/png;base64," stringByAppendingString:[[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}] base64EncodedStringWithOptions:0]];
}
static void createFixture(void) {
    NSMutableArray *rules = [NSMutableArray new];
    NSArray *named = @[@[@"code", @"Ders çalışma", @"Preview, Visual Studio Code"], @[@"word", @"Word", @"Microsoft Word"], @[@"pdf", @"Okuma", @"Books"]];
    for (NSArray *rule in named) [rules addObject:@{@"id":rule[0], @"name":rule[1], @"enabled":@YES, @"priority":@(60 - (NSInteger)rules.count * 10),
        @"matcher":@{@"kind":@"app", @"value":rule[2]}, @"action":@{@"kind":@"play"}}];
    NSDictionary *data = @{
        @"settings": @{@"language":@"tr", @"enabled":@YES, @"rules":rules},
        @"status": @{@"context":@{@"app":@"Visual Studio Code"}, @"activeRule":@"code", @"manualOverride":@NO,
            @"keep":@{@"kept":@NO, @"music":@{@"title":@"Evening Set"}},
            @"player":@{@"id":@"browser:music.youtube.com", @"name":@"YouTube Music", @"artwork":coverFixture(.6), @"trackId":@"track-a",
                @"duration":@180, @"position":@35, @"canSeek":@YES, @"canNext":@YES, @"canPrevious":@YES, @"canQueue":@YES, @"canSave":@YES,
                @"liked":@NO, @"repeat":@"off", @"canRepeatOne":@YES, @"shuffle":@NO,
                @"track":@"A Walk Through the Quiet City", @"artist":@"Sunday Study Sessions", @"playing":@YES, @"canPlay":@YES, @"canPause":@YES}},
        @"searchSource":@"YouTube Music", @"hasCollection":@YES, @"hasUpcoming":@YES, @"hasSuggestions":@YES, @"hasLyrics":@YES,
        @"library":@{@"recents":@[@{@"kind":@"playlist", @"title":@"Evening Set", @"artist":@"Low Tide", @"url":@"https://music.youtube.com/playlist?list=PLx"}], @"favorites":@[]},
    };
    fixture = [NSJSONSerialization JSONObjectWithData:[NSJSONSerialization dataWithJSONObject:data options:0 error:nil] options:NSJSONReadingMutableContainers error:nil];
    NSData *catalogue = [NSData dataWithContentsOfFile:@"locales/en.json"];
    require(catalogue != nil, @"shared translation catalogue loaded");
    fixture[@"translations"] = [NSJSONSerialization JSONObjectWithData:catalogue options:0 error:nil];
    sent = [NSMutableArray new];
    publishFixture();
}
static NSDictionary *last(NSString *name) {
    for (NSDictionary *command in sent.reverseObjectEnumerator) if ([command[@"name"] isEqual:name]) return command[@"payload"];
    return nil;
}
static NSUInteger count(NSString *name) { return [[sent valueForKey:@"name"] indexesOfObjectsPassingTest:^BOOL(id value, NSUInteger i, BOOL *stop) {
    (void)i; (void)stop; return [value isEqual:name]; }].count; }
static DeskodyMenuEntry *entry(NSString *command) {
    for (DeskodyMenuEntry *entry in nativeMenu.entries) if ([entry.command isEqual:command]) return entry;
    return nil;
}

// MARK: Without showing anything

static void settle(NSTimeInterval seconds) { [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]]; }
static void answer(void (*receive)(const char *), NSString *question, NSDictionary *payload) {
    NSMutableDictionary *reply = [payload mutableCopy];
    reply[@"request"] = last(question)[@"request"];
    receive(jsonText(reply).UTF8String);
    settle(.05);
}
// The page has turned.
static void finish(void) { for (NSUInteger i = 0; nativeMenu.animation && i < 100; i++) settle(.02); }
static BOOL showsRules(void) { finish(); return !nativeMenu.ruleScroll.hiddenOrHasHiddenAncestor; }
// What is under the pointer there, as a click would find it.
static BOOL reaches(NSView *view) {
    finish();
    if (view.hiddenOrHasHiddenAncestor || !view.window) return NO;
    NSPoint point = [view convertPoint:NSMakePoint(NSMidX(view.bounds), NSMidY(view.bounds)) toView:nil];
    NSView *hit = [view.window.contentView hitTest:point];
    return hit == view || [hit isDescendantOf:view];
}
static void capture(NSString *name) {
    finish();
    for (NSString *appearance in @[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]) {
        nativeMenu.host.panel.appearance = [NSAppearance appearanceNamed:appearance];
        settle(.05);
        NSView *view = nativeMenu.content;
        NSBitmapImageRep *image = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:image];
        [[NSColor colorWithWhite:[appearance isEqual:NSAppearanceNameAqua] ? .95 : .16 alpha:1] setFill];
        NSRectFill(view.bounds);
        [NSGraphicsContext restoreGraphicsState];
        [view cacheDisplayInRect:view.bounds toBitmapImageRep:image];
        [[image representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[NSString stringWithFormat:@"/tmp/deskody-menu-%@-%@.png",
            name, [appearance isEqual:NSAppearanceNameAqua] ? @"light" : @"dark"] atomically:YES];
    }
    nativeMenu.host.panel.appearance = nil;
}
// Everything shown lies inside, one below the other.
static void requireLayout(NSString *message) {
    finish();
    CGFloat height = nativeMenu.content.frame.size.height;
    NSMutableArray<NSView *> *parts = [NSMutableArray new];
    for (NSView *view in @[nativeMenu.play, nativeMenu.resume, nativeMenu.suggestions, nativeMenu.upcoming, nativeMenu.drawer, nativeMenu.searchView,
        nativeMenu.ruleScroll, nativeMenu.errorLabel, nativeMenu.entriesDivider, nativeMenu.entries.firstObject, nativeMenu.entries.lastObject])
        if (!view.hiddenOrHasHiddenAncestor) [parts addObject:view];
    NSRect (^place)(NSView *) = ^(NSView *view) { return [view convertRect:view.bounds toView:nativeMenu.content]; };
    BOOL ordered = YES;
    for (NSUInteger i = 1; i < parts.count; i++) ordered = ordered && (NSMinY(place(parts[i])) >= NSMaxY(place(parts[i - 1])) - 1.5);
    if (!ordered) for (NSView *view in parts) fprintf(stderr, "%s %s\n", view.className.UTF8String, NSStringFromRect(place(view)).UTF8String);
    require(ordered && NSMaxY(parts.lastObject.frame) <= height && NSEqualSizes(nativeMenu.content.frame.size, nativeMenu.host.panel.frame.size), message);
}
static NSEvent *key(unsigned short code) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:nativeMenu.host.panel.windowNumber
        context:nil characters:@"" charactersIgnoringModifiers:@"" isARepeat:NO keyCode:code];
}
static void openHidden(void) {
    [nativeMenu.host setValue:@YES forKey:@"visible"];
    [nativeMenu opened];
    settle(.05);
}
// Follows a page while it turns. The heights of the panel, from the first change to the last.
static NSArray<NSNumber *> *watch(NSString *message) {
    NSMutableArray *heights = [NSMutableArray arrayWithObject:@(NSHeight(nativeMenu.host.panel.frame))];
    CGFloat top = NSMaxY(nativeMenu.host.panel.frame);
    NSTimeInterval start = CACurrentMediaTime();
    while (nativeMenu.animation) {
        settle(.008);
        CGFloat height = NSHeight(nativeMenu.host.panel.frame);
        if (height != [heights.lastObject doubleValue]) [heights addObject:@(height)];
        require(NSMaxY(nativeMenu.host.panel.frame) == top && NSMaxY(nativeMenu.entries.lastObject.frame) + 6 == height, @"the entries stay at the moving lower edge");
        if (CACurrentMediaTime() - start > 1) require(NO, @"a page turns in less than a second");
    }
    printf("%s: %.2f s, %lu heights, %s\n", message.UTF8String, CACurrentMediaTime() - start, (unsigned long)heights.count, [[heights componentsJoinedByString:@" "] UTF8String]);
    return heights;
}
static BOOL steady(NSArray<NSNumber *> *heights) {
    BOOL grows = YES, shrinks = YES;
    for (NSUInteger i = 1; i < heights.count; i++) {
        grows = grows && heights[i].doubleValue >= heights[i - 1].doubleValue;
        shrinks = shrinks && heights[i].doubleValue <= heights[i - 1].doubleValue;
    }
    return grows || shrinks;
}
static void testTurning(NSArray *songs) {
    BOOL still = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    NSArray *few = [songs subarrayWithRange:NSMakeRange(0, 2)];
    finish();
    CGFloat height = NSHeight(nativeMenu.host.panel.frame);
    [nativeMenu.upcoming performClick:nil];
    require(NSHeight(nativeMenu.host.panel.frame) == height && nativeMenu.drawer.alphaValue == 0 && nativeMenu.rulesPage.alphaValue == 1 && !nativeMenu.rulesPage.hidden,
        @"a page starts to turn from what was there");
    require(![nativeMenu.pages hitTest:NSMakePoint(290, 60)] || ![[nativeMenu.pages hitTest:NSMakePoint(290, 60)] isDescendantOf:nativeMenu.rulesPage], @"the page that leaves takes no clicks");
    settle(.05);
    require(nativeMenu.rulesPage.alphaValue < 1 && NSHeight(nativeMenu.host.panel.frame) == height, @"the rules fade while the songs are on their way");
    require(nativeMenu.drawer.alphaValue == 0, @"a quick answer comes without a word about loading");
    answer(deskody_menu_drawer, @"upcoming", @{@"upcoming":few});
    NSArray *heights = watch(@"rules to up next");
    require(steady(heights) && (still || heights.count > 6) && nativeMenu.drawer.alphaValue == 1 && nativeMenu.rulesPage.hidden, @"the panel goes to its new height in one move");
    [nativeMenu.lyrics performClick:nil];
    require(nativeMenu.ghost && nativeMenu.leaving == nativeMenu.ghost, @"up next leaves as a picture");
    height = NSHeight(nativeMenu.host.panel.frame);
    settle(.5);
    require(nativeMenu.drawer.alphaValue == 1 && !nativeMenu.animation && !nativeMenu.ghost && NSHeight(nativeMenu.host.panel.frame) == height, @"a slow answer is announced, in the same room");
    answer(deskody_menu_drawer, @"lyrics", @{@"lyrics":@{@"text":@"Streetlights hum above the bay\nNobody asks the tide to stay\n\nA\nB\nC\nD\nE\nF\nG\nH", @"source":@"Test"}});
    require(nativeMenu.animation != nil, @"then the words fade in");
    heights = watch(@"up next to lyrics");
    require(steady(heights) && nativeMenu.drawer.alphaValue == 1, @"and the panel follows them");
    [nativeMenu.lyrics performClick:nil];
    settle(.06);
    [nativeMenu.upcoming performClick:nil];
    settle(.04);
    [nativeMenu.upcoming performClick:nil];
    watch(@"three quick clicks");
    require(!nativeMenu.page && !nativeMenu.rulesPage.hidden && nativeMenu.rulesPage.alphaValue == 1 && !nativeMenu.ghost && nativeMenu.pages.subviews.count == 5, @"quick clicks end in order");
    require(reaches(nativeMenu.ruleSwitches[@"code"]), @"the rules can be used again");
    [nativeMenu.search performClick:nil];
    require(steady(watch(@"rules to search")) && nativeMenu.searchView.alphaValue == 1, @"search turns in one move too");
    [nativeMenu.search performClick:nil];
    settle(.03);
    [nativeMenu.host hide];
    require(!nativeMenu.animation && !nativeMenu.ghost && nativeMenu.rulesPage.alphaValue == 1, @"closing ends a turn");
    openHidden();
    require(!nativeMenu.animation, @"the panel opens without one");
}
static void testContent(void) {
    createFixture();
    NSStatusItem *item = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    item.button.image = symbol(@"waveform");
    // The tray library puts a view over the button as well.
    NSView *library = [[NSView alloc] initWithFrame:item.button.bounds];
    [item.button addSubview:library];
    require(deskody_menu_create((__bridge void *)item, action), @"panel attached to a status item");
    require([item.button.subviews.lastObject isKindOfClass:DeskodyStatusTarget.class] && !item.menu, @"a click on the icon belongs to the panel");
    openHidden();
    NSArray *controls = @[nativeMenu.like, nativeMenu.save, nativeMenu.previous, nativeMenu.back, nativeMenu.play, nativeMenu.forward, nativeMenu.next,
        nativeMenu.repeat, nativeMenu.shuffle, nativeMenu.search, nativeMenu.library, nativeMenu.keep, nativeMenu.upcoming, nativeMenu.lyrics];
    for (DeskodyMenuButton *button in controls) require(reaches(button) && button.enabled && button.accessibilityLabel.length, [button.accessibilityLabel ?: @"button" stringByAppendingString:@": reachable and named"]);
    for (NSUInteger i = 1; i < 9; i++) require(NSMaxX([controls[i - 1] frame]) <= NSMinX([controls[i] frame]), @"player buttons do not overlap");
    require(!nativeMenu.suggestionsHeading.hidden && count(@"suggestions") == 1, @"suggestions are read when the panel opens");
    CGFloat height = nativeMenu.content.frame.size.height;
    NSMutableArray *songs = [NSMutableArray new];
    for (NSUInteger i = 0; i < 12; i++) [songs addObject:@{@"kind":@"track", @"title":[NSString stringWithFormat:@"Harbour Lights %lu", (unsigned long)i + 1], @"artist":@"Low Tide",
        @"url":[NSString stringWithFormat:@"https://music.youtube.com/watch?v=song%07lu", (unsigned long)i], @"entry":[NSString stringWithFormat:@"%c", (char)('a' + i)]}];
    void (^covers)(void (*)(const char *), NSString *) = ^(void (*receive)(const char *), NSString *question) {
        for (NSUInteger i = 0; i < songs.count; i++) answer(receive, question, @{@"urls":@[songs[i][@"url"]], @"artwork":coverFixture(i / 12.0)});
    };
    answer(deskody_menu_suggestions, @"suggestions", @{@"songs":songs});
    covers(deskody_menu_suggestions, @"suggestions");
    require(nativeMenu.suggestions.covers.count == 12 && reaches(nativeMenu.suggestions.covers[6]) && NSWidth(nativeMenu.suggestions.frame) == 7 * 42 - 6, @"seven suggestions fit");
    require(nativeMenu.content.frame.size.height == height, @"arriving suggestions move nothing");
    requireLayout(@"the panel is laid out from the top down");
    capture(@"rules");
    NSView *second = nativeMenu.suggestions.covers[1];
    [nativeMenu.suggestions pointAt:[second convertPoint:NSMakePoint(18, 18) toView:nil]];
    require([nativeMenu.track.stringValue isEqual:@"Harbour Lights 2"], @"the suggestion under the pointer is named");
    [nativeMenu.suggestions pointAt:NSMakePoint(-1, -1)];
    require([nativeMenu.track.stringValue hasPrefix:@"A Walk"], @"then the current song again");
    [second accessibilityPerformPress];
    require([last(@"playTarget") isEqual:(@{@"kind":@"track", @"title":@"Harbour Lights 2", @"artist":@"Low Tide", @"url":songs[1][@"url"]})] && nativeMenu.busy, @"a suggestion plays");
    require(!nativeMenu.play.enabled && entry(@"quit").enabled && !entry(@"notch").enabled, @"one command follows another");
    settle(.15);
    require(!nativeMenu.busy && nativeMenu.play.enabled, @"the answer frees the controls");
    [nativeMenu.refresh performClick:nil];
    require([last(@"suggestions")[@"more"] isEqual:@YES] && nativeMenu.suggestions.refreshing && !nativeMenu.refresh.enabled, @"the small button asks for others");
    answer(deskody_menu_suggestions, @"suggestions", @{@"error":@"Test: başka yok"});
    require([nativeMenu.errorLabel.stringValue isEqual:@"Test: başka yok"] && nativeMenu.suggestions.covers.count == 12, @"without others the old ones stay and the reason shows");
    requireLayout(@"an error has its own room");
    nativeMenu.localError = nil;

    testTurning(songs);
    [nativeMenu.like performClick:nil]; settle(.15);
    require([last(@"like") isEqual:(@{@"playerId":@"browser:music.youtube.com", @"trackId":@"track-a", @"liked":@YES})]
        && [nativeMenu.like.accessibilityLabel isEqual:@"Beğeniyi geri al"], @"the heart likes this song");
    [nativeMenu.repeat performClick:nil]; settle(.15);
    require([lastTransport[@"action"][@"mode"] isEqual:@"all"], @"repeat the list");
    [nativeMenu.repeat performClick:nil]; settle(.15);
    require([lastTransport[@"action"][@"mode"] isEqual:@"one"], @"then one song");
    [nativeMenu.repeat performClick:nil]; settle(.15);
    require([lastTransport[@"action"][@"mode"] isEqual:@"off"], @"then nothing");
    [nativeMenu.shuffle performClick:nil]; settle(.15);
    require([lastTransport[@"action"][@"on"] isEqual:@YES], @"shuffle");
    fixture[@"status"][@"player"][@"playing"] = @NO; publishFixture(); [nativeMenu sync];
    [nativeMenu.forward performClick:nil]; settle(.15);
    require([lastTransport[@"action"][@"position"] doubleValue] == 45, @"ten seconds forward");
    [nativeMenu.back performClick:nil]; settle(.15);
    require([lastTransport[@"action"][@"position"] doubleValue] == 35 && [nativeMenu.elapsed.stringValue isEqual:@"0:35"], @"ten seconds back");
    [nativeMenu.keep performClick:nil]; settle(.15);
    deskody_menu_kept("Visual Studio Code açılınca çalacak: Evening Set"); settle(.05);
    require(count(@"keep") == 1 && reaches(nativeMenu.undo) && [nativeMenu.errorLabel.stringValue containsString:@"Evening Set"], @"the pin says what it saved");
    requireLayout(@"the way back has room");
    [nativeMenu.undo performClick:nil]; settle(.15);
    require(count(@"undoKeep") == 1 && nativeMenu.undo.hidden, @"and can be undone");

    [nativeMenu.upcoming performClick:nil];
    require(!showsRules() && [nativeMenu.drawer.kind isEqual:@"upcoming"] && [last(@"upcoming")[@"playerId"] isEqual:@"browser:music.youtube.com"], @"up next takes the place of the rules");
    answer(deskody_menu_drawer, @"upcoming", @{@"upcoming":songs});
    covers(deskody_menu_drawer, @"upcoming");
    require(nativeMenu.drawer.rows.count == 12 && reaches(nativeMenu.drawer.rows[0]), @"the songs that follow");
    requireLayout(@"up next fits");
    ((DeskodyNotchSong *)nativeMenu.drawer.rows[1]).pointed = YES;
    capture(@"upcoming");
    [((DeskodyNotchSong *)nativeMenu.drawer.rows[3]).next performClick:nil];
    require([last(@"queueEdit") isEqual:(@{@"playerId":@"browser:music.youtube.com", @"entry":@"d", @"edit":@{@"kind":@"move"}})]
        && [((DeskodyNotchSong *)nativeMenu.drawer.rows[0]).entry isEqual:@"d"], @"play next moves the song at once");
    NSUInteger reads = count(@"upcoming");
    settle(.15);
    require(count(@"upcoming") == reads + 1, @"the queue is read again after a change");
    answer(deskody_menu_drawer, @"upcoming", @{@"upcoming":songs});
    DeskodyNotchSong *first = (DeskodyNotchSong *)nativeMenu.drawer.rows[0];
    NSEvent *(^mouse)(NSEventType, CGFloat) = ^(NSEventType type, CGFloat y) {
        return [NSEvent mouseEventWithType:type location:[nativeMenu.drawer.scroll.contentView convertPoint:NSMakePoint(120, y) toView:nil] modifierFlags:0
            timestamp:0 windowNumber:nativeMenu.host.panel.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
    };
    [first mouseDown:mouse(NSEventTypeLeftMouseDown, 18)];
    [first mouseDragged:mouse(NSEventTypeLeftMouseDragged, 92)];
    require(first.lifted && nativeMenu.host.holding(), @"a song can be dragged");
    capture(@"drag");
    [nativeMenu.host dismiss];
    require(nativeMenu.open, @"nothing closes the panel during a drag");
    [first mouseUp:mouse(NSEventTypeLeftMouseUp, 92)];
    require([last(@"queueEdit")[@"edit"] isEqual:(@{@"kind":@"move", @"after":@"c"})], @"a drop names the song above");
    // The window is not on screen, so it closes now, as after a click elsewhere during the drag.
    require(!nativeMenu.open && !nativeMenu.page && !nativeMenu.timer, @"what was put off happens after the drop");
    settle(.15);
    require(!nativeMenu.busy, @"a closed panel still takes its answer");

    openHidden();
    require(showsRules() && nativeMenu.suggestions.covers.count == 12, @"it opens with the rules and the suggestions it had");
    [nativeMenu.lyrics performClick:nil];
    answer(deskody_menu_drawer, @"lyrics", @{@"lyrics":@{@"text":@"Streetlights hum above the bay\nNobody asks the tide to stay", @"source":@"Test"}});
    require([nativeMenu.drawer.words.stringValue hasPrefix:@"Streetlights"], @"the words of the song");
    requireLayout(@"the words fit");
    capture(@"lyrics");
    [nativeMenu.lyrics performClick:nil];
    require(!nativeMenu.drawer.kind && showsRules(), @"the same button brings the rules back");

    [nativeMenu.library performClick:nil];
    require(nativeMenu.searchView.browsing && nativeMenu.host.panel.firstResponder == nativeMenu.searchView.field.currentEditor, @"the library takes the keyboard");
    answer(deskody_menu_search, @"collection", @{@"collection":@[@{@"kind":@"playlist", @"title":@"Evening Set", @"artist":@"Low Tide", @"url":@"https://music.youtube.com/playlist?list=PLx"},
        @{@"kind":@"album", @"title":@"North Pier", @"artist":@"Low Tide", @"url":@"https://music.youtube.com/browse/MPREb_x"}]});
    require(nativeMenu.searchView.rows.count == 2 && reaches(nativeMenu.searchView.rows[1]), @"its lists and albums");
    requireLayout(@"the library fits");
    capture(@"library");
    [nativeMenu.search performClick:nil];
    require([nativeMenu.page isEqual:@"search"] && !nativeMenu.searchView.browsing && nativeMenu.searchView.rows.count == 1, @"search follows with what was played before");
    nativeMenu.searchView.field.stringValue = @"harbour";
    [nativeMenu.searchView controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:nil]];
    settle(.5);
    require([last(@"search")[@"query"] isEqual:@"harbour"], @"it searches while typing");
    answer(deskody_menu_search, @"search", @{@"tracks":songs});
    capture(@"search");
    requireLayout(@"results fit");
    require(NSMaxX(nativeMenu.searchView.kinds.lastObject.frame) <= 20 + dmWidth - 2 * dmMargin, @"so do the kinds of result");
    failNext = YES;
    [(NSButton *)nativeMenu.searchView.rows[0] performClick:nil]; settle(.15);
    require([nativeMenu.searchView.message containsString:@"başarısız"] && nativeMenu.page && !nativeMenu.localError, @"a result that does not start explains itself there");
    [(NSButton *)nativeMenu.searchView.rows[0] performClick:nil]; settle(.15);
    require(!nativeMenu.page && showsRules(), @"a result plays and the rules return");
    [nativeMenu.save performClick:nil];
    require([last(@"playlists")[@"trackId"] isEqual:@"track-a"], @"saving asks for the user's playlists");
    answer(deskody_menu_search, @"playlists", @{@"playlists":@[@{@"id":@"PL1", @"title":@"Road Trip", @"saved":@NO}]});
    fixture[@"status"][@"player"][@"trackId"] = @"track-b"; publishFixture(); [nativeMenu sync];
    [(NSButton *)nativeMenu.searchView.rows[0] performClick:nil]; settle(.15);
    require([last(@"savePlaylist") isEqual:(@{@"playerId":@"browser:music.youtube.com", @"trackId":@"track-a", @"playlist":@"PL1"})], @"the song the user meant is saved");
    require([nativeMenu.errorLabel.stringValue isEqual:@"“Road Trip” listesine kaydedildi"] && nativeMenu.undo.hidden, @"and the panel says so");

    [nativeMenu.upcoming performClick:nil];
    require([nativeMenu handleKey:key(53)] && nativeMenu.open && !nativeMenu.page, @"Escape first leaves a page");
    require([nativeMenu handleKey:key(125)] && nativeMenu.entries[0].chosen, @"the arrow keys walk through the entries");
    [nativeMenu handleKey:key(126)];
    require(entry(@"quit").chosen && !nativeMenu.entries[0].chosen, @"around the end as well");
    [nativeMenu handleKey:key(125)]; [nativeMenu handleKey:key(125)];
    [nativeMenu handleKey:key(36)]; settle(.15);
    require([fixture[@"settings"][@"notchEnabled"] isEqual:@NO] && !entry(@"notch").checked && nativeMenu.open, @"Return presses one");

    [nativeMenu.upcoming performClick:nil];
    fixture[@"hasUpcoming"] = fixture[@"hasSuggestions"] = fixture[@"hasLyrics"] = fixture[@"hasCollection"] = @NO;
    fixture[@"searchSource"] = NSNull.null;
    fixture[@"status"][@"player"] = [NSNull null];
    [fixture[@"status"] removeObjectForKey:@"keep"];
    publishFixture(); [nativeMenu sync];
    require(!nativeMenu.page && nativeMenu.upcoming.hidden && nativeMenu.lyrics.hidden && nativeMenu.search.hidden && nativeMenu.library.hidden
        && nativeMenu.like.hidden && nativeMenu.suggestions.hidden && nativeMenu.keep.hidden && !nativeMenu.play.enabled, @"without a player only the rules and entries remain");
    requireLayout(@"and take less room");
    capture(@"empty");
    [nativeMenu handleKey:key(53)];
    require(!nativeMenu.open, @"Escape then closes the panel");
    deskody_menu_destroy();
    require(item.button.subviews.count == 1, @"the status item is left as it was");
    [NSStatusBar.systemStatusBar removeStatusItem:item];
}

// MARK: On screen

@interface MenuTest : NSObject <NSApplicationDelegate, NSWindowDelegate>
@property(strong) NSWindow *source;
@property(strong) NSStatusItem *statusItem;
@property(copy) NSString *path;
@property BOOL host;
@property pid_t foregroundPID;
@property pid_t expectedForegroundPID;
@property NSInteger stage;
@end
@implementation MenuTest
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    if (self.host) {
        self.source = [[NSWindow alloc] initWithContentRect:NSMakeRect(120, 120, 800, 600)
            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
            backing:NSBackingStoreBuffered defer:NO];
        self.source.releasedWhenClosed = NO;
        self.source.title = @"Deskody · Geçici tam ekran testi";
        self.source.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
        self.source.delegate = self;
        NSTextField *label = [NSTextField labelWithString:@"Deskody tam ekran panelini doğruluyor…\nBu test penceresi otomatik kapanacak."];
        label.frame = NSMakeRect(30, 200, 730, 100);
        label.font = [NSFont systemFontOfSize:24];
        [self.source.contentView addSubview:label];
        [self.source makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            [self.source toggleFullScreen:nil];
        });
        [NSTimer scheduledTimerWithTimeInterval:0.2 repeats:YES block:^(NSTimer *timer) {
            if ([NSFileManager.defaultManager fileExistsAtPath:[self.path stringByAppendingString:@".stop"]]) {
                require((self.source.styleMask & NSWindowStyleMaskFullScreen) != 0 && self.source.onActiveSpace,
                    @"external host is still fullscreen on the active Space after panel test");
                [NSApp terminate:nil];
            }
        }];
        return;
    }

    self.foregroundPID = NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
    if (self.expectedForegroundPID) require(self.foregroundPID == self.expectedForegroundPID, @"external fullscreen fixture is active");
    require(self.foregroundPID != NSProcessInfo.processInfo.processIdentifier, @"another app is active before opening");
    createFixture();
    self.statusItem = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    self.statusItem.button.image = symbol(@"waveform");
    require(deskody_menu_create((__bridge void *)self.statusItem, action), @"panel attached to a real NSStatusItem");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 400 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        [self click];
        [NSTimer scheduledTimerWithTimeInterval:.3 target:self selector:@selector(step:) userInfo:nil repeats:YES];
    });
}
- (void)windowDidEnterFullScreen:(NSNotification *)notification {
    [@"ready" writeToFile:[self.path stringByAppendingString:@".ready"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
// Through the status item's own window, without moving the pointer.
- (void)click {
    NSWindow *window = self.statusItem.button.window;
    NSPoint point = [self.statusItem.button convertPoint:NSMakePoint(NSMidX(self.statusItem.button.bounds), NSMidY(self.statusItem.button.bounds)) toView:nil];
    for (NSNumber *type in @[@(NSEventTypeLeftMouseDown), @(NSEventTypeLeftMouseUp)])
        [window sendEvent:[NSEvent mouseEventWithType:type.unsignedIntegerValue location:point modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
            windowNumber:window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1]];
}
// AppKit calls an application active while its nonactivating panel has the keyboard. What
// counts is that the other one keeps the front and the menu bar, and gets the keyboard back.
- (void)requireForeground:(NSString *)message {
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    require(workspace.frontmostApplication.processIdentifier == self.foregroundPID && workspace.menuBarOwningApplication.processIdentifier == self.foregroundPID
        && (nativeMenu.open || !NSApp.active), message);
}
- (void)step:(NSTimer *)timer {
    DeskodyNotchPanel *panel = nativeMenu.host.panel;
    switch (self.stage++) {
        case 0: {
            require(nativeMenu.open && panel.visible && panel.onActiveSpace, @"a click opens the panel in the current Space");
            require(panel.keyWindow, @"the panel takes the keyboard");
            [self requireForeground:@"opening does not activate Deskody"];
            require(self.statusItem.button.cell.highlighted, @"the icon stays highlighted");
            NSRect icon = [self.statusItem.button.window convertRectToScreen:[self.statusItem.button convertRect:self.statusItem.button.bounds toView:nil]];
            NSScreen *screen = self.statusItem.button.window.screen;
            require(NSMaxY(panel.frame) <= NSMinY(icon) && NSMinY(icon) - NSMaxY(panel.frame) < 6 && NSMinX(panel.frame) <= NSMidX(icon)
                && NSMaxX(panel.frame) >= NSMidX(icon) && NSContainsRect(screen.frame, panel.frame), @"it hangs below the icon, on the same screen");
            NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID));
            BOOL shown = NO;
            for (NSDictionary *window in windows) shown = shown || [window[(id)kCGWindowNumber] integerValue] == panel.windowNumber;
            require(shown, @"the window server shows it");
            [nativeMenu.flow performClick:nil];
            break;
        }
        case 1:
            require(!nativeMenu.busy && nativeMenu.flow.state == NSControlStateValueOff, @"a worker's result updates the switch");
            failNext = YES;
            [nativeMenu.ruleSwitches[@"code"] performClick:nil];
            break;
        case 2:
            require(!nativeMenu.busy && nativeMenu.ruleSwitches[@"code"].state == NSControlStateValueOn, @"a failed save restores the committed rule state");
            require([nativeMenu.errorLabel.stringValue containsString:@"başarısız"], @"the save error is visible");
            [nativeMenu.play performClick:nil];
            break;
        case 3:
            require([nativeMenu.play.accessibilityLabel isEqual:@"Müziği çal"], @"player state updates after a pause");
            [nativeMenu.ruleSwitches[@"word"] performClick:nil];
            break;
        case 4:
            require(nativeMenu.ruleSwitches[@"word"].state == NSControlStateValueOff && nativeMenu.open, @"a rule toggle keeps the panel open");
            fixture[@"settings"][@"language"] = @"en";
            publishFixture();
            break;
        case 5:
            require([nativeMenu.play.accessibilityLabel isEqual:@"Play music"] && [entry(@"quit").title isEqual:@"Quit Deskody"], @"the open panel switches to English");
            require(nativeMenu.ruleSwitches[@"word"].state == NSControlStateValueOff, @"the language keeps the committed rule state");
            fixture[@"status"][@"player"][@"duration"] = @171.237097;
            publishFixture(); [nativeMenu sync];
            require([nativeMenu.duration.stringValue isEqual:@"2:52"] && fabs(nativeMenu.seek.maxValue-171.187097)<.0001, @"the total is rounded without extending the seek range");
            fixture[@"status"][@"player"][@"duration"] = @240.15;
            fixture[@"status"][@"player"][@"displayDuration"] = @240;
            publishFixture(); [nativeMenu sync];
            require([nativeMenu.duration.stringValue isEqual:@"4:00"] && fabs(nativeMenu.seek.maxValue-240.1)<.0001, @"the provider's label does not change the seek bounds");
            [fixture[@"status"][@"player"] removeObjectForKey:@"displayDuration"];
            fixture[@"status"][@"player"][@"duration"] = @180;
            publishFixture(); [nativeMenu sync];
            [nativeMenu.next performClick:nil];
            break;
        case 6:
            require([lastTransport[@"action"][@"kind"] isEqual:@"next"], @"next sends a targeted transport request");
            [nativeMenu.previous performClick:nil];
            break;
        case 7:
            require([lastTransport[@"action"][@"kind"] isEqual:@"previous"], @"previous sends a targeted transport request");
            nativeMenu.seek.doubleValue = 75;
            [nativeMenu seekChanged:nativeMenu.seek];
            break;
        case 8:
            require([lastTransport[@"action"][@"kind"] isEqual:@"seek"] && [lastTransport[@"action"][@"trackId"] isEqual:@"track-a"] && [lastTransport[@"action"][@"position"] doubleValue] == 75, @"seek carries the position and the captured track");
            require([nativeMenu.elapsed.stringValue isEqual:@"1:15"], @"the paused timeline shows a successful seek");
            require(!entry(@"update"), @"no update entry without a new version");
            fixture[@"update"] = @"Deskody 9.8.7 sürümüne güncelle";
            publishFixture();
            [nativeMenu.search performClick:nil];
            break;
        case 9: {
            NSText *editor = nativeMenu.searchView.field.currentEditor;
            if (!editor || !panel.keyWindow) fprintf(stderr, "open %d, page %s, key %d, in front: %s\n", nativeMenu.open, nativeMenu.page.UTF8String,
                panel.keyWindow, NSWorkspace.sharedWorkspace.frontmostApplication.localizedName.UTF8String);
            require(editor && panel.firstResponder == editor && panel.keyWindow, @"the search field has the keyboard");
            [panel sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:panel.windowNumber
                context:nil characters:@"k" charactersIgnoringModifiers:@"k" isARepeat:NO keyCode:40]];
            require([nativeMenu.searchView.field.stringValue isEqual:@"k"], @"typing arrives");
            [self requireForeground:@"typing does not activate Deskody"];
            [self click];
            require(!nativeMenu.open && !panel.visible && !self.statusItem.button.cell.highlighted, @"a second click closes it");
            [self click];
            require(!nativeMenu.open, @"the closing click does not open it again");
            break;
        }
        case 10:
            [self requireForeground:@"closing keeps the other application in front"];
            [self.statusItem.button accessibilityPerformPress];
            require(nativeMenu.open, @"VoiceOver opens it");
            break;
        case 11:
            require([entry(@"update").title isEqual:@"Deskody 9.8.7 sürümüne güncelle"], @"a new version adds an update entry");
            require(self.statusItem.button.cell.highlighted, @"the icon is highlighted again");
            [NSApp postEvent:key(53) atStart:NO];
            break;
        case 12:
            require(!nativeMenu.open && !panel.visible, @"Escape closes it");
            [self click];
            break;
        case 13:
            require(nativeMenu.open, @"it opens again");
            [NSWorkspace.sharedWorkspace.notificationCenter postNotificationName:NSWorkspaceActiveSpaceDidChangeNotification object:nil];
            require(!nativeMenu.open, @"another Space closes it");
            break;
        default:
            [timer invalidate];
            [self requireForeground:@"the other application was never left"];
            deskody_menu_destroy();
            [NSStatusBar.systemStatusBar removeStatusItem:self.statusItem];
            [NSApp terminate:nil];
    }
}
@end
int main(int argc,const char **argv) { @autoreleasepool {
    [NSApplication sharedApplication];
    if (argc > 1 && !strcmp(argv[1], "--content")) {
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        testContent();
        return 0;
    }
    MenuTest *test = [MenuTest new];
    test.host = argc > 2 && strcmp(argv[1],"--host") == 0;
    if (test.host) test.path = [NSString stringWithUTF8String:argv[2]];
    if (argc > 2 && strcmp(argv[1],"--panel") == 0) test.expectedForegroundPID = atoi(argv[2]);
    [NSApp setActivationPolicy:test.host ? NSApplicationActivationPolicyRegular : NSApplicationActivationPolicyAccessory];
    NSApp.delegate = test;
    // As a fullscreen host it has to outlast the notch suite, which stops itself after 36 seconds.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (test.host ? 45 : 30) * NSEC_PER_SEC),dispatch_get_main_queue(),^{ require(NO,@"native test timed out"); });
    [NSApp run]; return 0;
} }
