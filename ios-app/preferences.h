// The player's choices, kept in the app's preferences.
#pragma once

#import <Foundation/Foundation.h>

namespace preferences {

inline NSString* const kVibration = @"Vibration";
inline NSString* const kSkipIntros = @"SkipIntroVideos";
inline NSString* const kFillDisplay = @"FillDisplay";
inline NSString* const kPerformanceDisplay = @"PerformanceDisplay";
inline NSString* const kBackgroundShaders = @"BackgroundShaderCompilation";

inline void RegisterDefaults(bool background_shaders) {
  [NSUserDefaults.standardUserDefaults registerDefaults:@{
    kVibration : @YES,
    kSkipIntros : @YES,
    kFillDisplay : @NO,
    kPerformanceDisplay : @NO,
    kBackgroundShaders : @(background_shaders),
  }];
}

inline bool Get(NSString* key) { return [NSUserDefaults.standardUserDefaults boolForKey:key]; }
inline void Set(NSString* key, bool value) {
  [NSUserDefaults.standardUserDefaults setBool:value forKey:key];
}

}  // namespace preferences
