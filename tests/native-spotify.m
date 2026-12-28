#import "../src-tauri/native/spotify.m"
#include <assert.h>
static NSURL *copyTool(NSURL *source, NSURL *directory, NSString *name) {
    NSURL *copy = [directory URLByAppendingPathComponent:name];
    assert([NSFileManager.defaultManager copyItemAtURL:source toURL:copy error:nil]);
    return copy;
}
// Any application can claim Spotify's bundle identifier. Only the signature tells them apart.
static void testSignature(void) {
    NSURL *directory = [[NSURL fileURLWithPath:NSTemporaryDirectory()]
        URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    assert([NSFileManager.defaultManager createDirectoryAtURL:directory
        withIntermediateDirectories:YES attributes:nil error:nil]);
    // Ad-hoc signed by the linker, signed by Apple, and not signed at all.
    assert(!moSignedBySpotify(NSBundle.mainBundle.executableURL));
    assert(!moSignedBySpotify([NSURL fileURLWithPath:@"/bin/ls"]));
    NSURL *script = [directory URLByAppendingPathComponent:@"spotify_cli"];
    assert([@"#!/bin/sh\n" writeToURL:script atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    assert(!moSignedBySpotify(script));
    assert(!moSignedBySpotify([directory URLByAppendingPathComponent:@"missing"]));
    NSURL *real = [NSURL fileURLWithPath:@"/Applications/Spotify.app/Contents/MacOS/spotify_cli"];
    if ([NSFileManager.defaultManager isExecutableFileAtPath:real.path]) {
        assert(moSignedBySpotify(real));
        assert(moSignedBySpotify(copyTool(real, directory, @"copy")));
        // One changed byte of its code.
        NSURL *changed = copyTool(real, directory, @"changed");
        NSFileHandle *file = [NSFileHandle fileHandleForUpdatingURL:changed error:nil];
        assert(file);
        [file seekToFileOffset:64 * 1024];
        uint8_t byte = ((const uint8_t *)[file readDataOfLength:1].bytes)[0] ^ 1;
        [file seekToFileOffset:64 * 1024];
        [file writeData:[NSData dataWithBytes:&byte length:1]];
        [file closeFile];
        assert(!moSignedBySpotify(changed));
        puts("Native Spotify: genuine and altered tool checked.");
    } else puts("Native Spotify: not installed, genuine tool not checked.");
    [NSFileManager.defaultManager removeItemAtURL:directory error:nil];
}
int main(void) { @autoreleasepool {
    testSignature();
    assert(mo_spotify_cli_path(NULL) == paramErr);
    char *path = (char *)1;
    int32_t code = mo_spotify_cli_path(&path);
    if (code == noErr) {
        assert(path != NULL);
        NSString *value = [NSString stringWithUTF8String:path];
        assert([value hasSuffix:@"/Contents/MacOS/spotify_cli"]);
        assert([NSFileManager.defaultManager isExecutableFileAtPath:value]);
        free(path);
    } else {
        assert(path == NULL);
        assert(code == procNotFound || code == fnfErr || code == errSecCSReqFailed);
    }
    puts("Native Spotify: running bundle resolver and ownership passed.");
    return 0;
} }
