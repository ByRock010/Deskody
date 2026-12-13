// In-memory fixtures only. Never open a device or ask for audio access in tests.
#import "../src-tauri/native/notch_audio.m"
static void check(BOOL ok, NSString *message);

static DNLevels tone(double sampleRate, double hz, float amplitude, BOOL planar) {
    DNAnalyzer analyzer = {0};
    dnConfigure(&analyzer, sampleRate);
    float data[1024];
    struct { UInt32 count; AudioBuffer buffers[2]; } input = {
        planar ? 2 : 1, {{planar ? 1 : 2, planar ? 2048 : 4096, data}, {1, 2048, data + 512}}
    };
    DNLevels result = {0};
    for (int block = 0; block < 20; ++block) {
        for (int i = 0; i < 512; ++i) {
            float sample = amplitude * sin(2 * M_PI * hz * (block * 512 + i) / sampleRate);
            data[planar ? i : 2*i] = sample;
            data[planar ? i+512 : 2*i+1] = -sample;
        }
        dnAnalyze(0, NULL, (AudioBufferList *)&input, NULL, NULL, NULL, &analyzer);
        if (block % 4 == 3) result = dnRead(&analyzer, result);
    }
    return result;
}

static void testBands(void) {
    const double hz[] = {60, 315, 1500, 8500};
    for (int i = 0; i < DNBandCount; ++i) {
        DNLevels stereo = tone(48000, hz[i], .15, NO);
        DNLevels planar = tone(44100, hz[i], .15, YES);
        BOOL dominant = stereo.band[i] > .5 && planar.band[i] > .5;
        for (int j = 0; j < DNBandCount; ++j) {
            if (i == j) continue;
            dominant &= stereo.band[i] > stereo.band[j] && planar.band[i] > planar.band[j];
        }
        check(dominant, [NSString stringWithFormat:@"%.0f Hz drives bar %d in both stereo layouts", hz[i], i+1]);
    }
    DNLevels loud = tone(48000, 60, .6, NO);
    DNLevels quiet = tone(48000, 60, .015, NO);
    check(loud.band[0] > quiet.band[0] && quiet.band[0] > 0 && loud.band[0] <= 1,
          @"bar heights track the signal level");
    DNAnalyzer empty = {0};
    DNLevels tail = dnRead(&empty, loud);
    check(tail.band[0] < loud.band[0] && tail.band[0] > 0, @"stale data decays smoothly");
    for (int i = 0; i < 30; ++i) tail = dnRead(&empty, tail);
    check(tail.band[0] == 0 && tone(44100, 60, 0, YES).band[0] == 0, @"silence settles at rest");
    NSString *yt = @"browser:music.youtube.com";
    NSMutableDictionary *settings = [@{@"provider":@"system", @"targetPlayer":yt, @"browserBridge":@YES} mutableCopy];
    NSMutableDictionary *status = [@{@"player":@{@"id":yt, @"playing":@YES}, @"bridgeConnected":@YES} mutableCopy];
    check(!dnAudioSource(settings, status), @"no implicit browser capture");
    settings[@"notchBrowser"] = @"chrome";
    check([dnAudioSource(settings, status) isEqual:@"com.google.chrome"], @"explicit browser selection");
    status[@"context"] = @{@"browserAudio":@YES};
    check(!dnAudioSource(settings, status), @"other browser audio blocks measurement when reported");
    settings[@"targetPlayer"] = @"com.apple.Music";
    check(!dnAudioSource(settings, status), @"stale metadata cannot tap the previous player");
    status[@"player"] = @{@"id":@"com.apple.Music", @"playing":@YES};
    check([dnAudioSource(settings, status) isEqual:@"com.apple.music"], @"Apple Music uses its own source");
    settings[@"provider"] = @"spotify";
    status[@"player"] = @{@"id":@"com.spotify.client", @"playing":@YES};
    check([dnAudioSource(settings, status) isEqual:@"com.spotify.client"], @"Spotify uses its own source");
    settings[@"spotifyWeb"] = @YES;
    check(!dnAudioSource(settings, status), @"Web API playback cannot tap local Spotify");
}

@interface FixtureNotchAudio : DeskodyNotchAudio
@property BOOL didStop;
@end
@implementation FixtureNotchAudio
- (void)refresh:(void (^)(BOOL))completion { completion(YES); }
- (DNLevels)levels { return (DNLevels){{.1, .9, .3, .2}}; }
- (void)stop { self.didStop = YES; }
@end
