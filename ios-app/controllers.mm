#include "controllers.h"

#import <GameController/GameController.h>
#import <UIKit/UIKit.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <expected>
#include <memory>
#include <utility>
#include <vector>

#include <rex/driver_module.h>
#include <rex/driver_registration.h>
#include <rex/hid/input_driver.h>
#include <rex/logging/log_category.h>

#include "pad_input.h"
#include "vibration.h"

namespace {

using namespace rex;
using namespace rex::hid;

// The controller in use, for the game and the app's screens. Any thread.
PadInput& ThePad() {
  static PadInput pad;
  return pad;
}

std::atomic<u64> g_revision{1};

// Main thread.
GCController* g_controller;          // in use
__weak GCController* g_gone;         // just disconnected, though iOS may still list it
u64 g_connections = 0;

// The controllers report here at once, whatever the main thread is doing.
dispatch_queue_t PadQueue() {
  static dispatch_queue_t queue = dispatch_queue_create(
      "controllers",
      dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
  return queue;
}

i16 Axis(float value) {
  return static_cast<i16>(std::lround(std::clamp(value, -1.0f, 1.0f) * 32767.0f));
}

u8 Trigger(float value) {
  return static_cast<u8>(std::lround(std::clamp(value, 0.0f, 1.0f) * 255.0f));
}

constexpr float kDpadAxis = 0.5f;  // how far a direction pad's axis goes to count as pressed

// Every change of the direction pad goes to the log as the controller gives it (the four buttons and
// the two axes) with the directions made of it. Any thread.
void LogDpad(bool up, bool down, bool left, bool right, float x, float y, u16 buttons) {
  static std::atomic<u32> logged{0};
  const auto step = [](float value) { return u32(std::lround(std::clamp(value, -1.0f, 1.0f) * 4) + 4); };
  const u32 now = u32(up) | u32(down) << 1 | u32(left) << 2 | u32(right) << 3 | step(x) << 4 |
                  step(y) << 8 | 1u << 31;
  if (logged.exchange(now) == now) {
    return;
  }
  std::fprintf(stderr, "Dpad: raw up %d down %d left %d right %d, x %+.2f y %+.2f -> %s%s%s%s%s\n", up, down,
               left, right, x, y, buttons & kPadDPadUp ? "up " : "", buttons & kPadDPadDown ? "down " : "",
               buttons & kPadDPadLeft ? "left " : "", buttons & kPadDPadRight ? "right " : "",
               buttons & (kPadDPadUp | kPadDPadDown | kPadDPadLeft | kPadDPadRight) ? "" : "nothing");
}

PadState ReadGamepad(GCExtendedGamepad* gamepad) {
  PadState state;
  const auto add = [&state](GCControllerButtonInput* button, u16 bit) {
    if (button.isPressed) {
      state.buttons |= bit;
    }
  };
  // The direction pad is read both ways it is offered: as four buttons and as two axes. Either
  // one alone would do on a controller that reports both; one that reports only one still works.
  GCControllerDirectionPad* dpad = gamepad.dpad;
  const bool up = dpad.up.isPressed, down = dpad.down.isPressed;
  const bool left = dpad.left.isPressed, right = dpad.right.isPressed;
  const float x = dpad.xAxis.value, y = dpad.yAxis.value;
  state.buttons |= (up || y > kDpadAxis ? kPadDPadUp : 0) | (down || y < -kDpadAxis ? kPadDPadDown : 0) |
                   (left || x < -kDpadAxis ? kPadDPadLeft : 0) | (right || x > kDpadAxis ? kPadDPadRight : 0);
  LogDpad(up, down, left, right, x, y, state.buttons);
  add(gamepad.buttonA, kPadA);
  add(gamepad.buttonB, kPadB);
  add(gamepad.buttonX, kPadX);
  add(gamepad.buttonY, kPadY);
  add(gamepad.leftShoulder, kPadLeftShoulder);
  add(gamepad.rightShoulder, kPadRightShoulder);
  add(gamepad.leftThumbstickButton, kPadLeftThumb);
  add(gamepad.rightThumbstickButton, kPadRightThumb);
  add(gamepad.buttonMenu, kPadStart);
  add(gamepad.buttonOptions, kPadBack);
  state.left_trigger = Trigger(gamepad.leftTrigger.value);
  state.right_trigger = Trigger(gamepad.rightTrigger.value);
  state.thumb_lx = Axis(gamepad.leftThumbstick.xAxis.value);
  state.thumb_ly = Axis(gamepad.leftThumbstick.yAxis.value);
  state.thumb_rx = Axis(gamepad.rightThumbstick.xAxis.value);
  state.thumb_ry = Axis(gamepad.rightThumbstick.yAxis.value);
  return state;
}

// Main thread. The controller to use: the one touched last, or any other that is connected.
GCController* Choose() {
  GCController* current = GCController.current;
  NSArray<GCController*>* all = GCController.controllers;
  if (current.extendedGamepad && current != g_gone && [all containsObject:current]) {
    return current;
  }
  for (GCController* controller in all) {
    if (controller.extendedGamepad && controller != g_gone) {
      return controller;
    }
  }
  return nil;
}

// Main thread, whenever a controller came, went or became the one in use, and once a frame.
void Update() {
  GCController* chosen = Choose();
  if (chosen == g_controller) {
    return;
  }
  g_controller.extendedGamepad.valueChangedHandler = nil;
  g_controller = chosen;
  const u64 device = chosen ? ++g_connections : 0;
  const std::string name = chosen ? (chosen.vendorName ?: @"Controller").UTF8String : "";
  GCExtendedGamepad* gamepad = chosen.extendedGamepad;
  PadInput::Read read;
  if (gamepad) {
    // The game's threads have no autorelease pool of their own.
    read = [gamepad] { @autoreleasepool { return ReadGamepad(gamepad); } };
  }
  ThePad().SetDevice(device, name, std::move(read));
  g_revision.fetch_add(1);
  std::fprintf(stderr, "Controller: %s\n", chosen ? name.c_str() : "none");
  if (!chosen) {
    vibration::SetMotors(0, 0);
    return;
  }
  chosen.handlerQueue = PadQueue();
  // Menu, View and Share belong to the game while it runs, where iOS allows it.
  for (GCControllerButtonInput* button in chosen.physicalInputProfile.allButtons) {
    button.preferredSystemGestureState = GCSystemGestureStateDisabled;
  }
  gamepad.valueChangedHandler = ^(GCExtendedGamepad*, GCControllerElement*) {
    ThePad().Event(device);
  };
}

Error NotConnected() { return Error(ErrorCategory::kNotFound, "the controller disconnected"); }

class GameControllerDriver final : public IInputDriver {
 public:
  std::string_view GetName() const override { return "gamecontroller"; }
  Result<void> Initialize(IDriverContext&) override { return Ok(); }
  void Shutdown() override { vibration::SetMotors(0, 0); }

  u64 GetDeviceRevision() const override { return g_revision.load(); }

  void EnumerateDevices(std::vector<PadDevice>& out) override {
    out.clear();
    const PadInput::Device in_use = ThePad().GetDevice();
    if (in_use.id == 0) {
      return;
    }
    PadDevice device;
    device.id = PadDeviceID{in_use.id};
    device.name = in_use.name;
    device.info.type = PadType::kStandard;
    out.push_back(std::move(device));
  }

  Result<PadState> GetDeviceState(PadDeviceID id) override {
    const auto state = ThePad().GameState(id.value);
    if (!state) {
      return std::unexpected(NotConnected());
    }
    return *state;
  }

  Result<PadCapabilities> GetDeviceCapabilities(PadDeviceID id) override {
    if (id.value == 0 || ThePad().GetDevice().id != id.value) {
      return std::unexpected(NotConnected());
    }
    PadCapabilities capabilities;
    capabilities.supported.buttons = 0xF3FF;
    capabilities.supported.left_trigger = 0xFF;
    capabilities.supported.right_trigger = 0xFF;
    capabilities.supported.thumb_lx = 0x7FFF;
    capabilities.supported.thumb_ly = 0x7FFF;
    capabilities.supported.thumb_rx = 0x7FFF;
    capabilities.supported.thumb_ry = 0x7FFF;
    capabilities.motors.left_motor = 0xFFFF;
    capabilities.motors.right_motor = 0xFFFF;
    return capabilities;
  }

  // The motors are the phone's, so the strength does not depend on the controller.
  Result<void> SetDeviceVibration(PadDeviceID, const PadVibration& motors) override {
    vibration::SetMotors(motors.left_motor, motors.right_motor);
    return Ok();
  }

  u16 TakeDevicePresses(PadDeviceID id) override {
    return ThePad().TakeGamePresses(id.value);
  }
};

std::unique_ptr<IDriver> CreateDriver() { return std::make_unique<GameControllerDriver>(); }

// Offers the driver above to the runtime, which asks for it because hid.drivers names it.
class GameControllerModule final : public IModule, public IDriverModule {
 public:
  REX_MODULE_SERVES(::rex::IDriverModule)

  std::string_view GetName() const override { return "rexhid-gamecontroller"; }

  std::span<const DriverRegistration> GetDrivers() const override {
    static constexpr DriverRegistration kOnlyDriver{DriverType::kInput, "gamecontroller",
                                                    GraphicsFamily::kNone, &CreateDriver};
    return {&kOnlyDriver, 1};
  }

  // The module needs nothing from the runtime and holds nothing.
  Result<void> Connect(IInterfaceFactory&) override { return Ok(); }
  Result<void> Init() override { return Ok(); }
  void Shutdown() override {}
  void Disconnect() override {}

  IInterface* QueryInterface(std::string_view name, u32 version) override {
    return FindModuleInterface<IDriverModule>(*this, name, version);
  }
};

}  // namespace

namespace controllers {

void Start() {
  NSNotificationCenter* center = NSNotificationCenter.defaultCenter;
  [center addObserverForName:GCControllerDidConnectNotification object:nil
                       queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification* note) {
                         if (note.object == g_gone) {
                           g_gone = nil;
                         }
                         Update();
                       }];
  [center addObserverForName:GCControllerDidDisconnectNotification object:nil
                       queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification* note) {
                         g_gone = note.object;
                         Update();
                       }];
  [center addObserverForName:GCControllerDidBecomeCurrentNotification object:nil
                       queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification*) { Update(); }];
  // A nil queue: at once, before the app stops.
  [center addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:nil
                  usingBlock:^(NSNotification*) { ThePad().SetActive(false); }];
  [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil
                  usingBlock:^(NSNotification*) { ThePad().SetActive(true); }];
  Update();
}

void Refresh() {
  Update();
  const std::string line = ThePad().TakeLogLine();
  if (!line.empty()) {
    std::fprintf(stderr, "%s\n", line.c_str());
  }
}

bool IsConnected() { return ThePad().GetDevice().id != 0; }

std::string Name() { return ThePad().GetDevice().name; }

uint32_t TakeMenuPresses() { return ThePad().TakeMenuPresses(); }

std::string PressNames(uint32_t buttons) {
  static constexpr const char* kNames[] = {"up", "down", "left", "right", "A", "B", "Menu", "X", "Y"};
  std::string names;
  for (int i = 0; i < 9; ++i) {
    if (buttons & 1u << i) {
      names += names.empty() ? "" : "+";
      names += kNames[i];
    }
  }
  return names;
}

void KeepPressesFromUIKit(UIView* view) {
  GCEventInteraction* interaction = [[GCEventInteraction alloc] init];
  interaction.handledEventTypes = GCUIEventTypeGamepad;
  [view addInteraction:interaction];
}

bool TakeSettingsHold() { return ThePad().TakeSettingsHold(); }

void SetGameInput(bool enabled) { ThePad().SetGameInput(enabled); }

rex::IModule& InputModule() {
  static GameControllerModule module;
  return module;
}

}  // namespace controllers
