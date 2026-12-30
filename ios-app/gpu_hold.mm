#include "gpu_hold.h"

#import <UIKit/UIKit.h>

#include <atomic>
#include <chrono>
#include <cstdio>

#include "metal_driver.h"
#include "vibration.h"

// The Vulkan driver finds this flag by its name in the running program and hands no work to the
// GPU while it is not 0. So the name and the type are fixed, the symbol has to be exported, and
// the linker must keep it although nothing in the app reads it.
extern "C" {
__attribute__((visibility("default"), used)) std::atomic<int> rex_host_gpu_paused{0};
}

namespace gpu_hold {
namespace {

// How long the driver may take to finish its work when the app goes to the background. iOS gives
// an app about five seconds there and takes no GPU work afterwards.
constexpr uint32_t kBackgroundWaitMs = 3000;

uint32_t g_reasons = 0;  // main thread only
bool g_owed = false;     // the driver has not taken the present state yet

// Brings vibration, the flag and the Metal driver in line with g_reasons. True when the Metal
// driver confirmed the state; false also when it is not loaded (yet).
bool Apply(uint32_t wait_ms) {
  const bool held = g_reasons != 0;
  vibration::SetAllowed(!held);
  rex_host_gpu_paused.store(held ? 1 : 0);
  const auto set_paused = metal_driver::Function<bool (*)(bool, uint32_t)>("RexMetalSetPaused");
  const bool taken = set_paused && set_paused(held, wait_ms);
  g_owed = !taken;
  return taken;
}

void Follow(NSNotificationName name, void (^react)(void)) {
  // No queue: the block runs at once on the thread that posts, which is the main thread here.
  [NSNotificationCenter.defaultCenter addObserverForName:name
                                                  object:nil
                                                   queue:nil
                                              usingBlock:^(NSNotification*) { react(); }];
}

}  // namespace

void Set(Reason reason, bool hold) {
  const uint32_t before = g_reasons;
  g_reasons = hold ? (before | reason) : (before & ~uint32_t(reason));
  if ((before == 0) == (g_reasons == 0)) {
    return;
  }
  std::fprintf(stderr, "Hold: the game %s (reasons %u)\n",
               g_reasons ? "stands still" : "goes on", g_reasons);
  Apply(0);
}

void Refresh() {
  if (g_owed) {
    Apply(0);
  }
}

void ObserveApp() {
  if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
    g_reasons |= kInactive;
  }
  Apply(0);

  Follow(UIApplicationWillResignActiveNotification, ^{ Set(kInactive, true); });
  Follow(UIApplicationDidBecomeActiveNotification, ^{ Set(kInactive, false); });
  Follow(UIApplicationDidEnterBackgroundNotification, ^{
    Set(kInactive, true);
    // Once more, and this time wait: what the GPU already has must be done when this returns.
    using Clock = std::chrono::steady_clock;
    const Clock::time_point began = Clock::now();
    const bool finished = Apply(kBackgroundWaitMs);
    const long long ms =
        std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now() - began).count();
    std::fprintf(stderr, "Hold: in the background, GPU work %s after %lld ms\n",
                 finished ? "finished" : "NOT finished", ms);
  });
}

}  // namespace gpu_hold
