#import <Cocoa/Cocoa.h>
#import <Security/Security.h>

// Any application can claim Spotify's bundle identifier, and a tool started from here
// runs with Deskody's macOS permissions. Require Spotify's own Developer ID signature.
static bool moSignedBySpotify(NSURL *tool) {
    SecStaticCodeRef code = NULL;
    SecRequirementRef spotify = NULL;
    bool trusted = SecStaticCodeCreateWithPath((__bridge CFURLRef)tool, kSecCSDefaultFlags, &code) == errSecSuccess
        && SecRequirementCreateWithString(CFSTR("anchor apple generic"
               " and certificate 1[field.1.2.840.113635.100.6.2.6] exists"
               " and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
               " and certificate leaf[subject.OU] = \"2FNC3A47ZF\""), kSecCSDefaultFlags, &spotify) == errSecSuccess
        && SecStaticCodeCheckValidity(code, kSecCSStrictValidate | kSecCSCheckAllArchitectures, spotify) == errSecSuccess;
    if (code) CFRelease(code);
    if (spotify) CFRelease(spotify);
    return trusted;
}

// Resolve the tool shipped inside the running Spotify bundle, including installs
// outside /Applications. Never launch, activate, reopen or send PCtx to Spotify.
// Ownership: caller releases the UTF-8 result with mo_free.
int32_t mo_spotify_cli_path(char **output) {
    @autoreleasepool {
        if (!output) return paramErr;
        *output = NULL;
        NSRunningApplication *spotify = [NSRunningApplication
            runningApplicationsWithBundleIdentifier:@"com.spotify.client"].firstObject;
        if (!spotify || spotify.terminated) return procNotFound;
        NSURL *tool = [spotify.bundleURL URLByAppendingPathComponent:@"Contents/MacOS/spotify_cli"];
        if (!tool || ![NSFileManager.defaultManager isExecutableFileAtPath:tool.path]) return fnfErr;
        if (!moSignedBySpotify(tool)) return errSecCSReqFailed;
        *output = strdup(tool.path.UTF8String);
        return *output ? noErr : memFullErr;
    }
}
