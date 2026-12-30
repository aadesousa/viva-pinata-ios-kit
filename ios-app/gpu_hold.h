// Makes the game stand still. iOS refuses GPU work from an app that is not in the foreground, and
// the game would then wait without end for results that were dropped. Holding the renderer is also
// a pause the game cannot miss: it waits for the renderer within a frame or two.
#pragma once

#include <cstdint>

namespace gpu_hold {

enum Reason : uint32_t {
  kInactive = 1 << 0,      // the app is not in the foreground
  kSettings = 1 << 1,      // the settings are open
  kNoController = 1 << 2,  // there is nothing to play with
};

// Starts following the app in and out of the foreground. Main thread, once, before the game starts.
void ObserveApp();

// The game runs while no reason is set. Main thread.
void Set(Reason reason, bool hold);

// Repeats the last request while the driver was not there to take it. Main thread, often.
void Refresh();

}  // namespace gpu_hold
