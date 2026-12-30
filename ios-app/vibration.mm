#include "vibration.h"

#import <CoreHaptics/CoreHaptics.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>

// Used only on the queue below.
@interface HapticMotor : NSObject
- (void)setLow:(float)low high:(float)high;  // the pad's heavy and light motor, 0 to 1
@end

namespace {

std::atomic<uint32_t> g_motors{0};  // low in the lower half, high in the upper
std::atomic<bool> g_enabled{false};
std::atomic<bool> g_allowed{false};
std::atomic<uint32_t> g_sample{0};     // plays instead of the game's, whatever the switch says
std::atomic<uint32_t> g_sample_run{0};  // a new sample ends the one before it

dispatch_queue_t Queue() {
  static dispatch_queue_t queue = dispatch_queue_create("vibration", DISPATCH_QUEUE_SERIAL);
  return queue;
}

// The log shows the first strengths that reached Core Haptics, and the first failures. Queue only.
int g_logged_strengths = 0;
int g_logged_failures = 0;

void LogFailure(const char* what, NSError* error) {
  if (g_logged_failures < 20) {
    ++g_logged_failures;
    std::fprintf(stderr, "Vibration: %s: %s\n", what,
                 error ? error.localizedDescription.UTF8String : "no reason given");
  }
}

HapticMotor* Motor() {
  static HapticMotor* motor = [[HapticMotor alloc] init];
  return motor;
}

// Brings the phone's motor up to date with the values above.
void Apply() {
  dispatch_async(Queue(), ^{
    const uint32_t sample = g_sample.load();
    const uint32_t motors =
        sample ? sample : g_enabled.load() && g_allowed.load() ? g_motors.load() : 0;
    [Motor() setLow:float(motors & 0xFFFF) / 65535.0f high:float(motors >> 16) / 65535.0f];
  });
}

uint32_t Packed(float low, float high) {
  return uint32_t(low * 65535.0f) | uint32_t(high * 65535.0f) << 16;
}

// Part of a sample: these strengths from `after` milliseconds on, 0 to end it.
void SampleFrom(uint32_t run, int64_t after, uint32_t motors) {
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, after * NSEC_PER_MSEC), Queue(), ^{
    if (g_sample_run.load() == run) {
      g_sample.store(motors);
      Apply();
    }
  });
}

}  // namespace

@implementation HapticMotor {
  CHHapticEngine* _engine;
  id<CHHapticAdvancedPatternPlayer> _player;
  float _low, _high;
  bool _playing;
  CFTimeInterval _retryAt;  // after a failure, not before this time
}

- (instancetype)init {
  if (!(self = [super init]) || !vibration::IsSupported()) {
    return self;
  }
  NSError* error = nil;
  _engine = [[CHHapticEngine alloc] initAndReturnError:&error];
  if (!_engine) {
    std::fprintf(stderr, "Vibration: %s\n", error.localizedDescription.UTF8String);
    return self;
  }
  _engine.playsHapticsOnly = YES;  // keeps it away from the game's sound
  _engine.autoShutdownEnabled = YES;
  // iOS can stop or reset the engine; the next change of strength then starts it afresh.
  __weak HapticMotor* weak = self;
  _engine.stoppedHandler = ^(CHHapticEngineStoppedReason) {
    dispatch_async(Queue(), ^{ [weak forget]; });
  };
  _engine.resetHandler = ^{ dispatch_async(Queue(), ^{ [weak forget]; }); };
  return self;
}

- (void)forget {
  _player = nil;
  _playing = false;
  _low = _high = 0;
}

- (bool)play {
  NSError* error = nil;
  if (![_engine startAndReturnError:&error]) {  // does nothing while it runs
    LogFailure("the engine did not start", error);
    return false;
  }
  if (!_player) {
    CHHapticEventParameter* intensity = [[CHHapticEventParameter alloc]
        initWithParameterID:CHHapticEventParameterIDHapticIntensity value:1];
    CHHapticEventParameter* sharpness = [[CHHapticEventParameter alloc]
        initWithParameterID:CHHapticEventParameterIDHapticSharpness value:0];
    CHHapticEvent* event =
        [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticContinuous
                                      parameters:@[ intensity, sharpness ]
                                    relativeTime:0
                                        duration:20];
    CHHapticPattern* pattern = [[CHHapticPattern alloc] initWithEvents:@[ event ]
                                                            parameters:@[]
                                                                 error:&error];
    if (!pattern) {
      LogFailure("no pattern", error);
      return false;
    }
    _player = [_engine createAdvancedPlayerWithPattern:pattern error:&error];
    _player.loopEnabled = YES;
  }
  if (!_player || ![_player startAtTime:CHHapticTimeImmediate error:&error]) {
    LogFailure("the player did not start", error);
    return false;
  }
  return true;
}

- (void)setLow:(float)low high:(float)high {
  if (!_engine || (low == _low && high == _high)) {
    return;
  }
  NSError* error = nil;
  if (low <= 0 && high <= 0) {
    if (_playing) {
      [_player stopAtTime:CHHapticTimeImmediate error:&error];
    }
    _playing = false;
    _low = _high = 0;
    return;
  }
  if (!_playing) {
    if (CACurrentMediaTime() < _retryAt) {
      return;
    }
    if (![self play]) {
      _retryAt = CACurrentMediaTime() + 2;
      [self forget];
      return;
    }
  }
  _playing = true;
  _low = low;
  _high = high;
  // One actuator for two motors: as strong as the stronger one, and sharper the more the light
  // motor has the say. The phone's actuator is far smaller than a pad's motors, so weak rumble is
  // lifted: at its true strength it is not felt. 0.4 on the light motor becomes 0.47 instead of
  // 0.28, and the garden's faint ticks of 0.02 become 0.10.
  CHHapticDynamicParameter* intensity = [[CHHapticDynamicParameter alloc]
      initWithParameterID:CHHapticDynamicParameterIDHapticIntensityControl
                    value:std::pow(std::max(low, high * 0.7f), 0.6f)
             relativeTime:0];
  CHHapticDynamicParameter* sharpness = [[CHHapticDynamicParameter alloc]
      initWithParameterID:CHHapticDynamicParameterIDHapticSharpnessControl
                    value:0.8f * high / (low + high)
             relativeTime:0];
  if (![_player sendParameters:@[ intensity, sharpness ] atTime:CHHapticTimeImmediate error:&error]) {
    LogFailure("the strength was refused", error);
  } else if (g_logged_strengths < 20) {
    ++g_logged_strengths;
    std::fprintf(stderr, "Vibration: motors low %.2f high %.2f sent to the phone\n", low, high);
  }
}
@end

namespace vibration {

bool IsSupported() {
  static const bool supported = CHHapticEngine.capabilitiesForHardware.supportsHaptics;
  return supported;
}

void SetMotors(uint16_t low, uint16_t high) {
  const uint32_t motors = uint32_t(low) | uint32_t(high) << 16;
  if (g_motors.exchange(motors) != motors) {
    static std::atomic<bool> logged{false};
    if (motors != 0 && !logged.exchange(true)) {
      std::fprintf(stderr, "Vibration: first request from the game, low %u high %u, switch %s\n", low,
                   high, g_enabled.load() ? "on" : "off");
    }
    Apply();
  }
}

void SetEnabled(bool enabled) {
  if (g_enabled.exchange(enabled) != enabled) {
    Apply();
  }
}

void SetAllowed(bool allowed) {
  if (g_allowed.exchange(allowed) != allowed) {
    Apply();
  }
}

void PlaySample() {
  const uint32_t run = ++g_sample_run;
  SampleFrom(run, 0, Packed(0.8f, 0.4f));
  SampleFrom(run, 250, 0);
}

void PlayTest() {
  std::fprintf(stderr, "Vibration: test\n");
  const uint32_t run = ++g_sample_run;
  SampleFrom(run, 0, Packed(1.0f, 1.0f));     // full strength
  SampleFrom(run, 500, 0);
  SampleFrom(run, 1000, Packed(0.4f, 0.4f));  // a medium rumble
  SampleFrom(run, 1500, 0);
  SampleFrom(run, 2000, Packed(0.0f, 0.4f));  // the light motor alone
  SampleFrom(run, 2500, 0);
}

}  // namespace vibration
