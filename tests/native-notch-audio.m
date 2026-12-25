// In-memory fixtures only. Never open a device or ask for audio access in tests.
#import "../src-tauri/native/notch_audio.m"
static void check(BOOL ok, NSString *message);

static void feedTone(DNAnalyzer *analyzer, double sampleRate, double hz, float amplitude, BOOL planar, int block) {
    float data[1024];
    struct { UInt32 count; AudioBuffer buffers[2]; } input = {
        planar ? 2 : 1, {{planar ? 1 : 2, planar ? 2048 : 4096, data}, {1, 2048, data + 512}}
    };
    for (int i = 0; i < 512; ++i) {
        float sample = amplitude * sin(2 * M_PI * hz * (block * 512 + i) / sampleRate);
        data[planar ? i : 2*i] = sample;
        data[planar ? i+512 : 2*i+1] = -sample;
    }
    dnAnalyze(0, NULL, (AudioBufferList *)&input, NULL, NULL, NULL, analyzer);
}

static DNLevels tone(double sampleRate, double hz, float amplitude, BOOL planar) {
    DNAnalyzer analyzer = {0};
    dnConfigure(&analyzer, sampleRate);
    DNMeter meter = {0};
    for (int block = 0; block < 20; ++block) {
        feedTone(&analyzer, sampleRate, hz, amplitude, planar, block);
        if (block % 4 == 3) dnRead(&analyzer, &meter);
    }
    return meter.levels;
}

// Loud, limited music: a full arrangement driven into soft clipping. Skip the
// first five seconds, then measure how much the bars still move and differ.
static void testDenseMix(void) {
    DNAnalyzer analyzer = {0};
    dnConfigure(&analyzer, 48000);
    DNMeter meter = {0};
    const int warmup = 5 * 60, ticks = 11 * 60;
    double sum[DNBandCount] = {0}, squares[DNBandCount] = {0}, spread = 0, pinned = 0;
    uint32_t random = 1;
    long position = 0;
    for (int tick = 1; tick <= ticks; ++tick) {
        while ((position + 512) * 60 <= tick * 48000L) {
            float data[1024];
            for (int i = 0; i < 512; ++i) {
                double t = (position + i) / 48000.0, beat = fmod(t, .5), offbeat = fmod(t + .5, 1), hat = fmod(t, .25);
                random = random * 1664525 + 1013904223;
                double noise = random / 2147483648.0 - 1, chord = 0;
                for (int k = 1; k < 12; ++k) chord += (sin(2*M_PI*110*k*t + k) + sin(2*M_PI*164.8*k*t)) / k;
                double mix = 1.1 * exp(-beat*14) * sin(2*M_PI*48*beat) + (.8*exp(-offbeat*16) + .35*exp(-hat*40) + .25) * noise
                    + .35*chord + .6*sin(2*M_PI*55*t);
                data[2*i] = data[2*i+1] = .7 * tanh(2.2 * mix);
            }
            struct { UInt32 count; AudioBuffer buffers[1]; } input = {1, {{2, sizeof(data), data}}};
            dnAnalyze(0, NULL, (AudioBufferList *)&input, NULL, NULL, NULL, &analyzer);
            position += 512;
        }
        DNLevels levels = dnRead(&analyzer, &meter);
        if (tick <= warmup) continue;
        float low = 1, high = 0;
        for (int i = 0; i < DNBandCount; ++i) {
            float value = levels.band[i];
            sum[i] += value; squares[i] += value * value;
            low = fminf(low, value); high = fmaxf(high, value);
            pinned += value > .8f;
        }
        spread += high - low;
    }
    double count = ticks - warmup, average = 0, movement = 0;
    for (int i = 0; i < DNBandCount; ++i) {
        double mean = sum[i] / count;
        average += mean / DNBandCount;
        movement += sqrt(fmax(0, squares[i] / count - mean * mean)) / DNBandCount;
    }
    spread /= count; pinned /= count * DNBandCount;
    check(average > .3 && average < .65 && movement > .08 && spread > .2 && pinned < .1,
        [NSString stringWithFormat:@"loud dense music keeps bars moving apart below the ceiling (average=%.2f movement=%.2f spread=%.2f pinned=%.0f%%)",
            average, movement, spread, pinned * 100]);
}

static void testBands(void) {
    testDenseMix();
    const double hz[DNBandCount] = {50, 130, 280, 610, 1300, 2700, 8500};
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
    DNLevels quiet = tone(48000, 60, .005, NO);
    check(loud.band[0] > quiet.band[0] && quiet.band[0] > .12 && loud.band[0] < 1,
          @"quiet audio moves the bars while loud peaks retain headroom");
    DNLevels lowRate = tone(16000, 6500, .15, YES);
    check(lowRate.band[6] > .5 && lowRate.band[6] > lowRate.band[5],
          @"the treble band remains distinct below a 16 kHz source's Nyquist limit");
    DNAnalyzer burst = {0};
    dnConfigure(&burst, 48000);
    feedTone(&burst, 48000, 610, .15, NO, 0);
    feedTone(&burst, 48000, 610, .15, NO, 1);
    DNMeter meter = {0};
    DNLevels onset = dnRead(&burst, &meter);
    check(onset.band[3] > .3, @"a short note moves its bar by the first display update");
    DNLevels tail = dnRead(&burst, &meter);
    check(tail.band[3] < onset.band[3] && tail.band[3] > .7 * onset.band[3], @"a late buffer decays smoothly");
    for (int i = 0; i < 60; ++i) tail = dnRead(&burst, &meter);
    check(tail.band[3] == 0 && tone(44100, 60, 0, YES).band[0] == 0, @"silence settles at rest");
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
- (DNLevels)levels { return (DNLevels){{.12, .34, .65, .89, .55, .76, .37}}; }
- (void)stop { self.didStop = YES; }
@end
