// Game controllers through Apple's GameController framework: Backbone, Xbox, PlayStation and other
// MFi pads all arrive as the same kind of gamepad. Serves the runtime as its input driver
// "gamecontroller", and the app's own screens.
#pragma once

#include <cstdint>
#include <string>

namespace rex {
class IModule;
}

#ifdef __OBJC__
@class UIView;
#endif

namespace controllers {

// Buttons for the app's own screens. The left stick counts as the direction pad.
enum MenuButton : uint32_t {
  kUp = 1 << 0,
  kDown = 1 << 1,
  kLeft = 1 << 2,
  kRight = 1 << 3,
  kAccept = 1 << 4,  // A
  kCancel = 1 << 5,  // B
  kStart = 1 << 6,   // Menu
  kDelete = 1 << 7,  // X, in the text entry
  kSpace = 1 << 8,   // Y, in the text entry
};

// Starts watching for controllers. Main thread, once.
void Start();

// Checks which controller is in use, and logs what it says. Main thread, once a frame.
void Refresh();

bool IsConnected();

// The name of the controller in use, empty without one.
std::string Name();

// The buttons that went down since the last call: read from the controller's state at each call
// and each frame, never from its change events. The left stick counts as a direction too.
uint32_t TakeMenuPresses();

// The names of these buttons for the log, e.g. "down+A".
std::string PressNames(uint32_t buttons);

// Whether View and Menu have been held together for a second. True once per hold.
bool TakeSettingsHold();

// Whether the game sees the controller. Buttons still held when it gets the controller back count
// only once they have been released, so the press that closed a screen does nothing in the game.
void SetGameInput(bool enabled);

#ifdef __OBJC__
// Says that this view and those in it take the controller through GameController only, so that
// UIKit makes no events of its own from the presses (GCEventInteraction, for the windows whose view
// controller is not a GCEventViewController).
void KeepPressesFromUIKit(UIView* view);
#endif

// The module with the input driver, to be registered with the runtime.
rex::IModule& InputModule();

}  // namespace controllers
