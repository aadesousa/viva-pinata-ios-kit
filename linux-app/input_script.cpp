// A controller that a test script works, for the Linux test program. The window never has the
// keyboard focus in a test, so the program attaches a virtual SDL gamepad to itself and plays the
// lines of a file on it.
//
// The file is named by the environment variable VIVA_INPUT. A test moves it into place with a
// rename; this code reads it, deletes it and carries out its lines:
//
//   a                    press A for 0.08 s
//   start 0.5            press Start for half a second
//   lt+a 0.3             several controls together
//   look-right*0.6 2     a stick or trigger pushed part of the way
//   hold lt              press and keep pressed while the next lines run
//   release lt
//   wait 1.5
//   unplug               take the controller away
//   plug                 bring a new one
//
// Every line except "wait" is followed by a rest of 0.05 s; test tools add these times up.

#include <SDL3/SDL.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <optional>
#include <sstream>
#include <string>
#include <string_view>
#include <thread>
#include <vector>

namespace {

constexpr double kPressSeconds = 0.08;
constexpr double kRestSeconds = 0.05;
constexpr auto kLookForFileEvery = std::chrono::milliseconds(50);

// What one word of a line stands for: a button, or an axis pushed to one end.
struct PadControl {
  std::string_view word;
  bool is_axis;
  int index;      // SDL_GamepadButton or SDL_GamepadAxis
  int direction;  // axis only: -1 or +1; 0 marks a trigger
};

constexpr PadControl kPadControls[] = {
    {"a", false, SDL_GAMEPAD_BUTTON_SOUTH, 0},
    {"b", false, SDL_GAMEPAD_BUTTON_EAST, 0},
    {"x", false, SDL_GAMEPAD_BUTTON_WEST, 0},
    {"y", false, SDL_GAMEPAD_BUTTON_NORTH, 0},
    {"lb", false, SDL_GAMEPAD_BUTTON_LEFT_SHOULDER, 0},
    {"rb", false, SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER, 0},
    {"l3", false, SDL_GAMEPAD_BUTTON_LEFT_STICK, 0},
    {"r3", false, SDL_GAMEPAD_BUTTON_RIGHT_STICK, 0},
    {"back", false, SDL_GAMEPAD_BUTTON_BACK, 0},
    {"start", false, SDL_GAMEPAD_BUTTON_START, 0},
    {"up", false, SDL_GAMEPAD_BUTTON_DPAD_UP, 0},
    {"down", false, SDL_GAMEPAD_BUTTON_DPAD_DOWN, 0},
    {"left", false, SDL_GAMEPAD_BUTTON_DPAD_LEFT, 0},
    {"right", false, SDL_GAMEPAD_BUTTON_DPAD_RIGHT, 0},
    {"lt", true, SDL_GAMEPAD_AXIS_LEFT_TRIGGER, 0},
    {"rt", true, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER, 0},
    // SDL's Y axes grow downwards.
    {"stick-up", true, SDL_GAMEPAD_AXIS_LEFTY, -1},
    {"stick-down", true, SDL_GAMEPAD_AXIS_LEFTY, +1},
    {"stick-left", true, SDL_GAMEPAD_AXIS_LEFTX, -1},
    {"stick-right", true, SDL_GAMEPAD_AXIS_LEFTX, +1},
    {"look-up", true, SDL_GAMEPAD_AXIS_RIGHTY, -1},
    {"look-down", true, SDL_GAMEPAD_AXIS_RIGHTY, +1},
    {"look-left", true, SDL_GAMEPAD_AXIS_RIGHTX, -1},
    {"look-right", true, SDL_GAMEPAD_AXIS_RIGHTX, +1},
};

// One control of a line with how far it is pushed.
struct Push {
  const PadControl* control;
  double amount;  // 0 to 1
};

std::atomic<unsigned> g_rumble_low{0};
std::atomic<unsigned> g_rumble_high{0};

// The game asked the pad to rumble. "low" is the heavy motor.
bool SDLCALL OnRumble(void*, Uint16 low, Uint16 high) {
  if (g_rumble_low.exchange(low) != low || g_rumble_high.exchange(high) != high) {
    g_rumble_high.store(high);
    std::fprintf(stderr, "rumble: low %u high %u (of 65535)\n", unsigned(low), unsigned(high));
  }
  return true;
}

class ScriptedPad {
 public:
  bool Plug() {
    if (stick_) {
      return true;
    }
    SDL_VirtualJoystickDesc pad_kind;
    SDL_INIT_INTERFACE(&pad_kind);
    pad_kind.type = SDL_JOYSTICK_TYPE_GAMEPAD;
    pad_kind.naxes = SDL_GAMEPAD_AXIS_COUNT;
    pad_kind.nbuttons = SDL_GAMEPAD_BUTTON_COUNT;
    pad_kind.name = "Scripted test pad";
    pad_kind.Rumble = &OnRumble;
    id_ = SDL_AttachVirtualJoystick(&pad_kind);
    stick_ = id_ ? SDL_OpenJoystick(id_) : nullptr;
    if (!stick_) {
      std::fprintf(stderr, "input script: the gamepad could not be made: %s\n", SDL_GetError());
      if (id_) {
        SDL_DetachVirtualJoystick(id_);
        id_ = 0;
      }
      return false;
    }
    // In a virtual joystick a trigger axis at 0 is half pressed; its rest is the lowest value.
    SDL_SetJoystickVirtualAxis(stick_, SDL_GAMEPAD_AXIS_LEFT_TRIGGER, SDL_JOYSTICK_AXIS_MIN);
    SDL_SetJoystickVirtualAxis(stick_, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER, SDL_JOYSTICK_AXIS_MIN);
    return true;
  }

  void Unplug() {
    if (!stick_) {
      return;
    }
    SDL_CloseJoystick(stick_);
    SDL_DetachVirtualJoystick(id_);
    stick_ = nullptr;
    id_ = 0;
  }

  bool IsPlugged() const { return stick_ != nullptr; }

  void Set(const Push& push, bool down) {
    if (!stick_) {
      return;
    }
    const PadControl& control = *push.control;
    if (!control.is_axis) {
      SDL_SetJoystickVirtualButton(stick_, control.index, down);
      return;
    }
    double value = 0;
    if (control.direction == 0) {
      const double span = double(SDL_JOYSTICK_AXIS_MAX) - SDL_JOYSTICK_AXIS_MIN;
      value = SDL_JOYSTICK_AXIS_MIN + (down ? push.amount * span : 0.0);
    } else if (down) {
      value = control.direction * push.amount * SDL_JOYSTICK_AXIS_MAX;
    }
    SDL_SetJoystickVirtualAxis(stick_, control.index, Sint16(std::lround(value)));
  }

 private:
  SDL_JoystickID id_ = 0;
  SDL_Joystick* stick_ = nullptr;
};

void Rest(double seconds) {
  if (seconds > 0) {
    const std::chrono::duration<double> length(seconds);
    std::this_thread::sleep_for(length);
  }
}

std::optional<double> Number(const std::string& text) {
  char* end = nullptr;
  const double value = std::strtod(text.c_str(), &end);
  if (end == text.c_str() || *end != '\0' || !std::isfinite(value)) {
    return std::nullopt;
  }
  return value;
}

// "lt+look-right*0.6" as pushes. Nothing when a word is not a control.
std::optional<std::vector<Push>> Pushes(const std::string& text) {
  std::vector<Push> pushes;
  std::istringstream parts(text);
  for (std::string part; std::getline(parts, part, '+');) {
    double amount = 1;
    if (const size_t star = part.find('*'); star != std::string::npos) {
      amount = std::clamp(Number(part.substr(star + 1)).value_or(1.0), 0.0, 1.0);
      part.resize(star);
    }
    const auto control = std::ranges::find(kPadControls, std::string_view(part), &PadControl::word);
    if (control == std::end(kPadControls)) {
      std::fprintf(stderr, "input script: \"%s\" is not a control\n", part.c_str());
      return std::nullopt;
    }
    pushes.push_back({control, amount});
  }
  if (pushes.empty()) {
    return std::nullopt;
  }
  return pushes;
}

void Carry(ScriptedPad& pad, const std::string& line) {
  std::istringstream reader(line);
  std::string first, second;
  reader >> first >> second;
  if (first.empty()) {
    return;
  }
  if (first == "wait") {
    Rest(Number(second).value_or(0));
    return;
  }
  if (first == "plug") {
    if (!pad.IsPlugged() && pad.Plug()) {
      std::fprintf(stderr, "input script: plugged in\n");
    }
  } else if (!pad.IsPlugged()) {
    // Nothing to press.
  } else if (first == "unplug") {
    pad.Unplug();
    std::fprintf(stderr, "input script: unplugged\n");
  } else if (first == "hold" || first == "release") {
    if (const auto pushes = Pushes(second)) {
      for (const Push& push : *pushes) {
        pad.Set(push, first == "hold");
      }
    }
  } else if (const auto pushes = Pushes(first)) {
    for (const Push& push : *pushes) {
      pad.Set(push, true);
    }
    Rest(second.empty() ? kPressSeconds : Number(second).value_or(kPressSeconds));
    for (const Push& push : *pushes) {
      pad.Set(push, false);
    }
  }
  Rest(kRestSeconds);
}

void Watch(ScriptedPad pad, std::filesystem::path file) {
  for (;;) {
    std::this_thread::sleep_for(kLookForFileEvery);
    std::ifstream in(file);
    if (!in) {
      continue;
    }
    std::stringstream script;
    script << in.rdbuf();
    in.close();
    std::error_code ignored;
    std::filesystem::remove(file, ignored);
    for (std::string line; std::getline(script, line);) {
      Carry(pad, line);
    }
  }
}

}  // namespace

// Called once when the game is about to start. Does nothing unless VIVA_INPUT names a file.
void StartScriptedPad() {
  const char* watched = std::getenv("VIVA_INPUT");
  if (watched == nullptr || watched[0] == '\0') {
    return;
  }
  SDL_SetHint(SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS, "1");
  if (!SDL_InitSubSystem(SDL_INIT_GAMEPAD)) {
    std::fprintf(stderr, "input script: SDL has no gamepad support: %s\n", SDL_GetError());
    return;
  }
  ScriptedPad pad;
  if (!pad.Plug()) {
    return;
  }
  std::fprintf(stderr, "input script: watching %s\n", watched);
  std::thread(Watch, pad, std::filesystem::path(watched)).detach();
}
