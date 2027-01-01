#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>
#import <CoreAudio/CoreAudio.h>
#import <ServiceManagement/ServiceManagement.h>
#include <dlfcn.h>
#include <libproc.h>

static id axValue(AXUIElementRef element, CFStringRef attribute) {
    CFTypeRef result = NULL;
    if (!element || AXUIElementCopyAttributeValue(element, attribute, &result) != kAXErrorSuccess) return nil;
    return CFBridgingRelease(result);
}

static NSString *axString(AXUIElementRef element, CFStringRef attribute) {
    id value = axValue(element, attribute);
    if ([value isKindOfClass:NSString.class]) return value;
    if ([value isKindOfClass:NSURL.class]) return [value absoluteString];
    return @"";
}

static char *jsonCopy(id object) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
    if (!data) return strdup("{}");
    char *result = malloc(data.length + 1);
    if (!result) return NULL;
    memcpy(result, data.bytes, data.length); result[data.length] = 0; return result;
}

static bool audioSupported(void) {
    return [NSProcessInfo.processInfo isOperatingSystemAtLeastVersion:(NSOperatingSystemVersion){14, 2, 0}];
}
static bool hasBundlePrefix(NSString *bundle, NSString *prefix) {
    return [bundle isEqualToString:prefix] || [bundle hasPrefix:[prefix stringByAppendingString:@"."]];
}

static bool isBrowserAudio(NSString *bundle) {
    for (NSString *prefix in @[@"com.apple.safari", @"com.apple.webkit", @"com.google.chrome",
                               @"org.chromium.chromium", @"org.mozilla.firefox", @"com.microsoft.edgemac",
                               @"com.brave.browser", @"company.thebrowser.browser", @"com.vivaldi.vivaldi",
                               @"com.operasoftware.opera"]) {
        if (hasBundlePrefix(bundle, prefix)) return true;
    }
    return false;
}

static bool processAudioActive(AudioObjectID process, AudioObjectPropertySelector selector) {
    AudioObjectPropertyAddress address = { selector, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    UInt32 active = 0, size = sizeof(active);
    return AudioObjectGetPropertyData(process, &address, 0, NULL, &size, &active) == noErr && active;
}

static bool isConferenceService(AudioObjectID process, NSString *bundle) {
    if ([bundle isEqualToString:@"com.apple.avconferenced"]) return true;
    if (bundle.length) return false;

    AudioObjectPropertyAddress address = { kAudioProcessPropertyPID, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    pid_t pid = 0;
    UInt32 size = sizeof(pid);
    if (AudioObjectGetPropertyData(process, &address, 0, NULL, &size, &pid) != noErr || pid <= 0) return false;
    char path[PROC_PIDPATHINFO_MAXSIZE];
    if (proc_pidpath(pid, path, sizeof(path)) <= 0) return false;
    NSString *executable = [NSString stringWithUTF8String:path];
    return [executable isEqualToString:@"/usr/libexec/avconferenced"]
        || ([executable hasPrefix:@"/System/Library/PrivateFrameworks/AVConference.framework/"]
            && [executable.lastPathComponent isEqualToString:@"avconferenced"]);
}

static void addAudioContext(NSMutableDictionary *context, NSString *excluded) {
    if (!audioSupported()) return;
    AudioObjectPropertyAddress address = { kAudioHardwarePropertyProcessObjectList, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &address, 0, NULL, &size) != noErr) return;
    NSMutableData *data = [NSMutableData dataWithLength:size];
    if (size && AudioObjectGetPropertyData(kAudioObjectSystemObject, &address, 0, NULL, &size, data.mutableBytes) != noErr) return;
    excluded = excluded.lowercaseString;
    bool other = false, browser = false, call = false;
    AudioObjectID *objects = data.mutableBytes;
    for (UInt32 i = 0; i < size / sizeof(AudioObjectID); ++i) {
        AudioObjectID process = objects[i];
        bool output = processAudioActive(process, kAudioProcessPropertyIsRunningOutput);
        if (!output && !processAudioActive(process, kAudioProcessPropertyIsRunningInput)) continue;
        CFStringRef value = NULL;
        UInt32 length = sizeof(value);
        address.mSelector = kAudioProcessPropertyBundleID;
        AudioObjectGetPropertyData(process, &address, 0, NULL, &length, &value);
        NSString *bundle = [CFBridgingRelease(value) lowercaseString];
        if (isConferenceService(process, bundle)
            || (output && (hasBundlePrefix(bundle, @"com.apple.facetime") || hasBundlePrefix(bundle, @"com.apple.mobilephone")))) {
            call = true;
            continue;
        }
        if (!output || !bundle.length || [bundle isEqualToString:@"dev.musicoptimizer.desktop"]
            || [bundle isEqualToString:@"com.apple.audio.coreaudiod"]
            || [bundle isEqualToString:@"com.apple.systemsoundserverd"]
            || [bundle isEqualToString:@"com.apple.notificationcenterui"]
            || [bundle isEqualToString:@"com.apple.usernoted"]
            || (excluded.length && hasBundlePrefix(bundle, excluded))) continue;
        if (isBrowserAudio(bundle)) browser = true;
        else other = true;
    }
    context[@"otherAudio"] = @(other);
    context[@"browserAudio"] = @(browser);
    context[@"callAudio"] = @(call);
}

static bool screenLocked(void) {
    NSDictionary *session = CFBridgingRelease(CGSessionCopyCurrentDictionary());
    return [session[@"CGSSessionScreenIsLocked"] boolValue];
}

char *mo_context(const char *excluded) {
    @autoreleasepool {
        NSRunningApplication *app = NSWorkspace.sharedWorkspace.frontmostApplication;
        NSString *title = @"", *document = @"", *url = @"";
        if (app && AXIsProcessTrusted()) {
            AXUIElementRef element = AXUIElementCreateApplication(app.processIdentifier);
            AXUIElementSetMessagingTimeout(element, 0.25);
            id window = axValue(element, kAXFocusedWindowAttribute);
            if (window) {
                AXUIElementRef w = (__bridge AXUIElementRef)window;
                title = axString(w, kAXTitleAttribute);
                document = axString(w, kAXDocumentAttribute);
                url = axString(w, CFSTR("AXURL"));
            }
            CFRelease(element);
        }
        NSMutableDictionary *context = [@{ @"app": app.localizedName ?: @"", @"appId": app.bundleIdentifier ?: @"", @"title": title,
          @"document": document.length ? document : NSNull.null, @"url": url.length ? url : NSNull.null,
          @"isBrowser": @NO, @"screenLocked": @(screenLocked()), @"source": @"NSWorkspace / Accessibility" } mutableCopy];
        addAudioContext(context, excluded ? [NSString stringWithUTF8String:excluded] : @"");
        return jsonCopy(context);
    }
}

static void (*contextChanged)(void);
@interface MOLockObserver : NSObject
@end
@implementation MOLockObserver
- (void)changed:(NSNotification *)notification { (void)notification; contextChanged(); }
@end

// Main thread, once. The callback only wakes the worker; it reads no context here.
void mo_observe_activation(void (*changed)(void)) {
    static id observer;
    static MOLockObserver *lock;
    if (observer || !changed) return;
    contextChanged = changed;
    lock = [MOLockObserver new];
    for (NSString *name in @[@"com.apple.screenIsLocked", @"com.apple.screenIsUnlocked"])
        // Deskody is never the active application here, which would hold these back.
        [NSDistributedNotificationCenter.defaultCenter addObserver:lock selector:@selector(changed:) name:name
            object:nil suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
    observer = [NSWorkspace.sharedWorkspace.notificationCenter
        addObserverForName:NSWorkspaceDidActivateApplicationNotification object:nil queue:nil
        usingBlock:^(NSNotification *notification) { (void)notification; changed(); }];
}

bool mo_accessibility(void) { return AXIsProcessTrusted(); }
bool mo_audio_supported(void) { return audioSupported(); }
void mo_request_accessibility(void) {
    @autoreleasepool { AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES}); }
}

// 0: not asked yet or unknown, 1: granted, 2: denied. Matches Consent in model.rs.
enum { MOUndetermined, MOGranted, MODenied };

static NSMutableDictionary<NSString *, NSNumber *> *automationStates(void) {
    static NSMutableDictionary *states;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ states = [NSMutableDictionary new]; });
    return states;
}
static bool isRunning(NSString *bundle) {
    return [NSRunningApplication runningApplicationsWithBundleIdentifier:bundle].count > 0;
}
// Can block indefinitely, with or without asking: background threads only.
static void updateAutomation(NSString *bundle, bool ask) {
    NSAppleEventDescriptor *target = [NSAppleEventDescriptor descriptorWithBundleIdentifier:bundle];
    OSStatus status = AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, ask);
    int state = status == noErr ? MOGranted : status == errAEEventNotPermitted ? MODenied : MOUndetermined;
    // A target that quit meanwhile says nothing about the permission.
    if (status == procNotFound) return;
    NSMutableDictionary *states = automationStates();
    @synchronized (states) { states[bundle] = @(state); }
}
// Return the last known state at once and refresh it in the background.
int mo_automation(const char *identifier) {
    @autoreleasepool {
        static NSMutableDictionary<NSString *, NSDate *> *started;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ started = [NSMutableDictionary new]; });
        NSString *bundle = [NSString stringWithUTF8String:identifier];
        NSMutableDictionary *states = automationStates();
        @synchronized (states) {
            NSDate *last = started[bundle];
            // The date is cleared when a check returns; retry a stuck one only rarely.
            if (isRunning(bundle) && (!last || last.timeIntervalSinceNow < -30)) {
                started[bundle] = NSDate.date;
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                    updateAutomation(bundle, false);
                    @synchronized (states) { [started removeObjectForKey:bundle]; }
                });
            }
            NSNumber *state = states[bundle];
            return state.intValue;
        }
    }
}
// The person pressed a button for this application. macOS can only ask while it
// runs, so start it behind the current window. Returns at once.
void mo_request_automation(const char *identifier) {
    @autoreleasepool {
        NSString *bundle = [NSString stringWithUTF8String:identifier];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            if (!isRunning(bundle)) {
                NSURL *url = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:bundle];
                if (!url) return;
                NSWorkspaceOpenConfiguration *configuration = [NSWorkspaceOpenConfiguration configuration];
                configuration.activates = NO;
                [NSWorkspace.sharedWorkspace openApplicationAtURL:url configuration:configuration completionHandler:nil];
                for (int i = 0; i < 60 && !isRunning(bundle); ++i) usleep(250000);
                // Apple events sent during launch can fail before the application answers.
                sleep(2);
            }
            updateAutomation(bundle, true);
        });
    }
}

// The icon of an installed application as PNG, or NULL when it is not installed.
unsigned char *mo_app_icon(const char *identifier, size_t *length) {
    @autoreleasepool {
        NSString *bundle = [NSString stringWithUTF8String:identifier];
        NSURL *url = bundle.length ? [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:bundle] : nil;
        NSImage *icon = url ? [NSWorkspace.sharedWorkspace iconForFile:url.path] : nil;
        if (!icon) return NULL;
        const NSInteger side = 128;
        NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:side pixelsHigh:side
            bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        NSGraphicsContext *context = bitmap ? [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap] : nil;
        if (!context) return NULL;
        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext.currentContext = context;
        context.imageInterpolation = NSImageInterpolationHigh;
        [icon drawInRect:NSMakeRect(0, 0, side, side) fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1];
        [NSGraphicsContext restoreGraphicsState];
        NSData *png = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        unsigned char *bytes = png.length ? malloc(png.length) : NULL;
        if (!bytes) return NULL;
        memcpy(bytes, png.bytes, png.length);
        *length = png.length;
        return bytes;
    }
}

// "bundle identifier\nname" of the default browser, or an empty string.
char *mo_default_browser(void) {
    @autoreleasepool {
        NSURL *url = [NSWorkspace.sharedWorkspace URLForApplicationToOpenURL:[NSURL URLWithString:@"https://example.com"]];
        NSString *bundle = url ? [NSBundle bundleWithURL:url].bundleIdentifier : nil;
        if (!bundle) return strdup("");
        return strdup([NSString stringWithFormat:@"%@\n%@", bundle, url.lastPathComponent.stringByDeletingPathExtension].UTF8String);
    }
}

// System audio has no public permission query. Without these symbols report it as
// granted: macOS then asks by itself when the live bars first listen.
static void *tccSymbol(const char *name) {
    void *framework = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_LAZY);
    return framework ? dlsym(framework, name) : NULL;
}
int mo_audio_permission(void) {
    int (*preflight)(CFStringRef, CFDictionaryRef) = tccSymbol("TCCAccessPreflight");
    if (!preflight || !tccSymbol("TCCAccessRequest")) return MOGranted;
    int state = preflight(CFSTR("kTCCServiceAudioCapture"), NULL);
    return state == 0 ? MOGranted : state == 1 ? MODenied : MOUndetermined;
}
void mo_request_audio(void) {
    void (*request)(CFStringRef, CFDictionaryRef, void (^)(BOOL)) = tccSymbol("TCCAccessRequest");
    if (!request) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        request(CFSTR("kTCCServiceAudioCapture"), NULL, ^(BOOL granted) { (void)granted; });
    });
}

// Login items, macOS 13+. Matches LoginStart in login.rs.
enum { MOLoginUnsupported, MOLoginOff, MOLoginOn, MOLoginBlocked };
static bool loginSupported(void) {
    return [NSProcessInfo.processInfo isOperatingSystemAtLeastVersion:(NSOperatingSystemVersion){13, 0, 0}];
}
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
int mo_login_start(void) {
    if (!loginSupported()) return MOLoginUnsupported;
    @autoreleasepool {
        switch (SMAppService.mainAppService.status) {
            case SMAppServiceStatusEnabled: return MOLoginOn;
            case SMAppServiceStatusRequiresApproval: return MOLoginBlocked;
            // Never registered is reported as either of the other two.
            default: return MOLoginOff;
        }
    }
}
void mo_set_login_start(bool enabled) {
    if (!loginSupported()) return;
    @autoreleasepool {
        NSError *error = nil;
        SMAppService *service = SMAppService.mainAppService;
        bool done = enabled ? [service registerAndReturnError:&error] : [service unregisterAndReturnError:&error];
        if (!done) NSLog(@"Deskody login item: %@", error);
    }
}
void mo_open_login_settings(void) {
    if (loginSupported()) dispatch_async(dispatch_get_main_queue(), ^{ [SMAppService openSystemSettingsLoginItems]; });
}
#pragma clang diagnostic pop

void mo_media_key(void) {
    @autoreleasepool {
        // NX_KEYTYPE_PLAY = 16; a system-defined media event, not an ordinary keyboard key.
        for (int state = 0xA; state <= 0xB; ++state) {
            NSEvent *event = [NSEvent otherEventWithType:NSEventTypeSystemDefined location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:8 data1:(16 << 16) | (state << 8) data2:-1];
            if (event.CGEvent) CGEventPost(kCGHIDEventTap, event.CGEvent);
        }
    }
}
void mo_free(char *pointer) { free(pointer); }
