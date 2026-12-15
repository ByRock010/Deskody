#pragma once
#import <Foundation/Foundation.h>

enum { DNBandCount = 7 };
typedef struct { float band[DNBandCount]; } DNLevels;

NSString *dnAudioSource(NSDictionary *settings, NSDictionary *status);

// One instance per visible, playing interval. Main-thread calls never wait for Core Audio.
@interface DeskodyNotchAudio : NSObject
@property(nonatomic, readonly, copy) NSString *sourceBundle;
- (instancetype)initWithSourceBundle:(NSString *)sourceBundle;
- (void)refresh:(void (^)(BOOL active))completion;
- (DNLevels)levels;
- (void)stop;
@end
