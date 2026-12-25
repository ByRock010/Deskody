#import "notch_audio.h"
#import <CoreAudio/CoreAudio.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#include <stdatomic.h>
#include <math.h>

// A tree of two-pole Butterworth crossovers. Keep channels independent so
// opposite-phase stereo doesn't disappear.
enum { DNSplitCount = DNBandCount - 1 };
// Leaves in frequency order. The last branch stays wide to cover the treble.
static const int dnBandLeaves[DNBandCount] = {7, 8, 9, 10, 11, 12, 6};
typedef struct { float g, gain; } DNCrossover;
typedef struct { float s1, s2; } DNFilter;
typedef struct {
    DNCrossover split[DNSplitCount];
    DNFilter state[2][DNSplitCount];
    float power[DNBandCount];
    UInt32 frames, window;
    _Atomic(float) peak[DNBandCount];
    atomic_bool received;
} DNAnalyzer;

static void dnConfigure(DNAnalyzer *a, double rate) {
    // Breadth-first order: split the spectrum in half, then split each child.
    const double cutoffs[DNSplitCount] = {900, 190, 3800, 85, 410, 1850};
    for (int i = 0; i < DNSplitCount; ++i) {
        float g = tan(M_PI * cutoffs[i] / rate);
        a->split[i] = (DNCrossover){g, 1 / (1 + g * (g + M_SQRT2))};
    }
    a->window = round(rate * .012);
    a->frames = 0;
    memset(a->state, 0, sizeof(a->state));
    memset(a->power, 0, sizeof(a->power));
    // A negative peak means no analysis window arrived since the display read.
    for (int i = 0; i < DNBandCount; ++i) atomic_store(&a->peak[i], -1);
    atomic_store(&a->received, false);
}

static inline void dnSplit(DNCrossover c, DNFilter *f, float x, float *low, float *high) {
    float mid = c.gain * (f->s1 + c.g * (x - f->s2));
    *low = f->s2 + c.g * mid;
    *high = x - M_SQRT2 * mid - *low;
    f->s1 = 2 * mid - f->s1;
    f->s2 = 2 * *low - f->s2;
}

// HAL real-time thread. No allocation, locks, ObjC messages, UI or IPC. Publish
// only peak 12 ms RMS values since the last display tick, never sample buffers.
static OSStatus dnAnalyze(AudioDeviceID device, const AudioTimeStamp *now,
                          const AudioBufferList *input, const AudioTimeStamp *inputTime,
                          AudioBufferList *output, const AudioTimeStamp *outputTime, void *context) {
    (void)device; (void)now; (void)inputTime; (void)output; (void)outputTime;
    DNAnalyzer *a = context;
    if (!input || !input->mNumberBuffers) return noErr;
    const AudioBuffer *first = &input->mBuffers[0];
    UInt32 stride = first->mNumberChannels;
    if (!first->mData || !stride || stride > 2) return noErr;
    UInt32 frames = first->mDataByteSize / (sizeof(float) * stride);
    const float *left = first->mData, *right = left + (stride - 1);
    if (stride == 1 && input->mNumberBuffers > 1) {
        const AudioBuffer *second = &input->mBuffers[1];
        if (!second->mData || second->mNumberChannels != 1) return noErr;
        right = second->mData;
        frames = MIN(frames, second->mDataByteSize / sizeof(float));
    }
    for (UInt32 frame = 0; frame < frames; ++frame) {
        for (int channel = 0; channel < 2; ++channel) {
            float x = (channel ? right : left)[frame * stride];
            DNFilter *state = a->state[channel];
            float spectrum[DNSplitCount + DNBandCount];
            spectrum[0] = isfinite(x) ? fmaxf(-1, fminf(x, 1)) : 0;
            for (int i = 0; i < DNSplitCount; ++i)
                dnSplit(a->split[i], &state[i], spectrum[i], &spectrum[2*i+1], &spectrum[2*i+2]);
            for (int i = 0; i < DNBandCount; ++i) {
                float sample = spectrum[dnBandLeaves[i]];
                a->power[i] += sample * sample;
            }
        }
        if (++a->frames < a->window) continue;
        for (int i = 0; i < DNBandCount; ++i) {
            float rms = sqrtf(a->power[i] / (2 * a->frames));
            float old = atomic_load(&a->peak[i]);
            while (old < rms && !atomic_compare_exchange_weak(&a->peak[i], &old, rms)) {}
            a->power[i] = 0;
        }
        a->frames = 0;
        atomic_store(&a->received, true);
    }
    return noErr;
}

// Display history per band, in decibels. Main thread only.
typedef struct {
    DNLevels levels;
    float average[DNBandCount], deviation[DNBandCount];
} DNMeter;

// A fixed loudness curve pins every bar near the top in dense, limited music.
// Place each bar by how far its band departs from its own recent average, in
// units of its usual variation. Absolute level only sets the resting height.
// Called once per display tick, up to 60 times per second.
static DNLevels dnRead(DNAnalyzer *a, DNMeter *meter) {
    // Upper bands typically have less energy.
    const float gain[DNBandCount] = {1, 1.05f, 1.15f, 1.35f, 1.6f, 1.9f, 2.3f};
    for (int i = 0; i < DNBandCount; ++i) {
        float rms = atomic_exchange(&a->peak[i], -1), level = rms * gain[i];
        float target = 0, value = meter->levels.band[i];
        // Silence rests the bar but keeps its history for the next note.
        if (level > .0008f) {
            float decibels = 20 * log10f(level);
            if (!meter->deviation[i]) {
                // Show the first note as a rise.
                meter->average[i] = decibels - 5;
                meter->deviation[i] = 4;
            }
            float change = fmaxf(-14, fminf(14, decibels - meter->average[i]));
            float rest = .15f + .35f * sqrtf(10 * level / (1 + 10 * level));
            // The minimum deviation keeps steady tones from magnifying ripple.
            float offset = tanhf(.55f * change / fmaxf(1.5f, meter->deviation[i]));
            target = rest + offset * (offset > 0 ? 1 - rest : rest);
            // Settle into a louder section in 0.8 s and a quieter one in 1.2 s.
            meter->average[i] += change / (60 * (change > 0 ? .8f : 1.2f));
            meter->deviation[i] += (fabsf(change) - meter->deviation[i]) / (60 * 3);
        }
        // Bridge a late buffer with a gentler decay.
        float release = rms < 0 ? .12f : .18f;
        value += (target - value) * (target > value ? .5f : release);
        meter->levels.band[i] = value < .001f ? 0 : value;
    }
    return meter->levels;
}

// Match both the committed target and the current player. A settings save can
// briefly publish new preferences together with the previous player's metadata.
NSString *dnAudioSource(NSDictionary *settings, NSDictionary *status) {
    NSDictionary *player = status[@"player"];
    if (![player isKindOfClass:NSDictionary.class] || ![player[@"playing"] isEqual:@YES]) return nil;
    NSString *identifier = player[@"id"];
    if ([settings[@"provider"] isEqual:@"spotify"]) {
        return ![settings[@"spotifyWeb"] boolValue] && [identifier isEqual:@"com.spotify.client"]
            ? @"com.spotify.client" : nil;
    }
    if (![settings[@"provider"] isEqual:@"system"] || ![identifier isEqual:settings[@"targetPlayer"]]) return nil;
    if ([identifier isEqual:@"com.apple.Music"] || [identifier isEqual:@"com.spotify.client"])
        return identifier.lowercaseString;
    if (![identifier isEqual:@"browser:music.youtube.com"] || ![settings[@"browserBridge"] isEqual:@YES]
        || ![status[@"bridgeConnected"] isEqual:@YES] || [status[@"context"][@"browserAudio"] isEqual:@YES]) return nil;
    // The Bridge has no browser PID. Only use a browser explicitly chosen by
    // the user, never infer it from the foreground app or other audible apps.
    NSDictionary *browsers = @{
        @"chrome": @"com.google.chrome", @"brave": @"com.brave.browser",
        @"edge": @"com.microsoft.edgemac", @"firefox": @"org.mozilla.firefox",
        @"chromium": @"org.chromium.chromium", @"arc": @"company.thebrowser.browser",
        @"vivaldi": @"com.vivaldi.vivaldi", @"opera": @"com.operasoftware.opera"
    };
    return browsers[settings[@"notchBrowser"] ?: @""];
}

static AudioObjectPropertyAddress dnAddress(AudioObjectPropertySelector selector) {
    return (AudioObjectPropertyAddress){selector, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
}

static NSArray<NSNumber *> *dnProcesses(NSString *bundle) {
    NSString *prefix = [bundle stringByAppendingString:@"."];
    AudioObjectPropertyAddress address = dnAddress(kAudioHardwarePropertyProcessObjectList);
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &address, 0, NULL, &size) || !size) return @[];
    NSMutableData *data = [NSMutableData dataWithLength:size];
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &address, 0, NULL, &size, data.mutableBytes)) return @[];
    const AudioObjectID *objects = data.bytes;
    NSMutableArray *matches = [NSMutableArray new];
    for (UInt32 i = 0; i < size / sizeof(AudioObjectID); ++i) {
        UInt32 active = 0, length = sizeof(active);
        address.mSelector = kAudioProcessPropertyIsRunningOutput;
        if (AudioObjectGetPropertyData(objects[i], &address, 0, NULL, &length, &active) || !active) continue;
        CFStringRef value = NULL;
        length = sizeof(value);
        address.mSelector = kAudioProcessPropertyBundleID;
        if (AudioObjectGetPropertyData(objects[i], &address, 0, NULL, &length, &value)) continue;
        NSString *identifier = [CFBridgingRelease(value) lowercaseString];
        if ([identifier isEqual:bundle] || [identifier hasPrefix:prefix]) [matches addObject:@(objects[i])];
    }
    return [matches sortedArrayUsingSelector:@selector(compare:)];
}

static dispatch_queue_t dnAudioQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("dev.musicoptimizer.notch.audio", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

@implementation DeskodyNotchAudio {
    DNAnalyzer _analyzer;
    DNMeter _meter;
    atomic_bool _stopped;
    // Only the audio setup queue touches the HAL handles and process list.
    NSArray<NSNumber *> *_processes;
    AudioObjectID _tap;
    AudioDeviceID _device, _output;
    AudioDeviceIOProcID _io;
    BOOL _started;
}

- (instancetype)initWithSourceBundle:(NSString *)sourceBundle {
    if (!(self = [super init])) return nil;
    if (![NSProcessInfo.processInfo isOperatingSystemAtLeastVersion:(NSOperatingSystemVersion){14, 2, 0}]) return nil;
    if (!sourceBundle.length) return nil;
    _sourceBundle = [sourceBundle copy];
    return self;
}

// The initializer guards all tap APIs without requiring Clang's availability
// helper in the final Rust executable.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
- (void)closeTap {
    if (_started) AudioDeviceStop(_device, _io);
    if (_io) AudioDeviceDestroyIOProcID(_device, _io);
    if (_device) AudioHardwareDestroyAggregateDevice(_device);
    if (_tap) AudioHardwareDestroyProcessTap(_tap);
    _started = NO;
    _io = NULL;
    _device = _tap = kAudioObjectUnknown;
}

- (BOOL)openTap {
    // Avoid a strong class reference at launch on pre-tap macOS versions.
    CATapDescription *tap = [[NSClassFromString(@"CATapDescription") alloc] initStereoMixdownOfProcesses:_processes];
    if (!tap) return NO;
    tap.UUID = NSUUID.UUID;
    tap.name = @"Deskody Notch";
    tap.privateTap = YES;
    tap.muteBehavior = CATapUnmuted;
    if (AudioHardwareCreateProcessTap(tap, &_tap) || atomic_load(&_stopped)) return NO;
    NSDictionary *config = @{
        @kAudioAggregateDeviceNameKey: tap.name,
        @kAudioAggregateDeviceUIDKey: NSUUID.UUID.UUIDString,
        @kAudioAggregateDeviceIsPrivateKey: @YES,
        @kAudioAggregateDeviceSubDeviceListKey: @[],
        @kAudioAggregateDeviceTapAutoStartKey: @NO,
        @kAudioAggregateDeviceTapListKey: @[@{ @kAudioSubTapUIDKey: tap.UUID.UUIDString }]
    };
    if (AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)config, &_device)) return NO;
    AudioStreamBasicDescription format = {0};
    UInt32 size = sizeof(format);
    AudioObjectPropertyAddress address = dnAddress(kAudioDevicePropertyStreamFormat);
    address.mScope = kAudioObjectPropertyScopeInput;
    if (AudioObjectGetPropertyData(_device, &address, 0, NULL, &size, &format)) {
        // A tap-only aggregate may not yet expose its device input stream.
        address = dnAddress(kAudioTapPropertyFormat);
        size = sizeof(format);
        if (AudioObjectGetPropertyData(_tap, &address, 0, NULL, &size, &format)) return NO;
    }
    if (format.mFormatID != kAudioFormatLinearPCM || !(format.mFormatFlags & kAudioFormatFlagIsFloat)
        || format.mBitsPerChannel != 32 || !(format.mSampleRate >= 16000 && format.mSampleRate <= 384000)) return NO;
    dnConfigure(&_analyzer, format.mSampleRate);
    if (AudioDeviceCreateIOProcID(_device, dnAnalyze, &_analyzer, &_io) || atomic_load(&_stopped)) return NO;
    _started = AudioDeviceStart(_device, _io) == noErr;
    return _started;
}
#pragma clang diagnostic pop

- (void)refresh:(void (^)(BOOL active))completion {
    dispatch_async(dnAudioQueue(), ^{
        if (atomic_load(&self->_stopped)) return;
        NSArray *processes = dnProcesses(self->_sourceBundle);
        AudioDeviceID output = kAudioObjectUnknown;
        UInt32 size = sizeof(output);
        AudioObjectPropertyAddress address = dnAddress(kAudioHardwarePropertyDefaultOutputDevice);
        AudioObjectGetPropertyData(kAudioObjectSystemObject, &address, 0, NULL, &size, &output);
        // Rebind after a route/process change or a stalled callback. Do not
        // repeatedly request access after a failed start on the same source.
        BOOL receiving = atomic_exchange(&self->_analyzer.received, false);
        if ([self->_processes isEqual:processes] && output == self->_output && (!self->_started || receiving)) return;
        [self closeTap];
        self->_processes = processes;
        self->_output = output;
        if (processes.count && !atomic_load(&self->_stopped) && ![self openTap]) [self closeTap];
        BOOL active = self->_started;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!atomic_load(&self->_stopped)) completion(active);
        });
    });
}

- (DNLevels)levels {
    return dnRead(&_analyzer, &_meter);
}

- (void)stop {
    atomic_store(&_stopped, true);
    dispatch_async(dnAudioQueue(), ^{ [self closeTap]; });
}
@end
