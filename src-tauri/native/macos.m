#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>
#import <CoreAudio/CoreAudio.h>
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
          @"isBrowser": @NO, @"source": @"NSWorkspace / Accessibility" } mutableCopy];
        addAudioContext(context, excluded ? [NSString stringWithUTF8String:excluded] : @"");
        return jsonCopy(context);
    }
}

// Main thread, once. The callback only wakes the worker; it reads no context here.
void mo_observe_activation(void (*changed)(void)) {
    static id observer;
    if (observer || !changed) return;
    observer = [NSWorkspace.sharedWorkspace.notificationCenter
        addObserverForName:NSWorkspaceDidActivateApplicationNotification object:nil queue:nil
        usingBlock:^(NSNotification *notification) { (void)notification; changed(); }];
}

bool mo_accessibility(void) { return AXIsProcessTrusted(); }
bool mo_audio_supported(void) { return audioSupported(); }
void mo_request_accessibility(void) {
    @autoreleasepool { AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES}); }
}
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
