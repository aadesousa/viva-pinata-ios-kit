// What the game and the app's screens get from the controller in use.
//
// The controller is read afresh whenever somebody asks. Its change events only catch presses that
// begin and end between two questions: were they the only source, one lost event would leave a stick
// or trigger held until it moves again. Plain C++, so that tests/pad_input_test.cpp can run it.
#pragma once

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <functional>
#include <mutex>
#include <optional>
#include <string>
#include <utility>

#include <rex/hid/pad.h>

#include "controllers.h"

class PadInput {
 public:
  using PadState = rex::hid::PadState;
  using Clock = std::chrono::steady_clock;
  using Read = std::function<PadState()>;

  struct Device {
    uint64_t id = 0;  // 0 without a controller, otherwise a new number for every connection
    std::string name;
  };

  // The controller in use from now on, or none (0). Everything held on the old one is released.
  void SetDevice(uint64_t id, std::string name, Read read) {
    std::lock_guard lock(mutex_);
    device_ = {id, std::move(name)};
    read_ = std::move(read);
    held_back_ = 0;
    Release();
    log_now_ = true;
    Refresh();
  }

  Device GetDevice() {
    std::lock_guard lock(mutex_);
    return device_;
  }

  // The controller says that something changed.
  void Event(uint64_t id) {
    std::lock_guard lock(mutex_);
    if (id == 0 || id != device_.id) {
      return;  // a late report of a controller no longer in use
    }
    Refresh();
    event_state_ = state_;
    ++events_;
  }

  // The state for the game, or nothing when that controller is gone.
  std::optional<PadState> GameState(uint64_t id) {
    std::lock_guard lock(mutex_);
    if (id == 0 || id != device_.id) {
      return std::nullopt;
    }
    Refresh();
    delivered_ = {};
    if (active_ && game_input_) {
      delivered_ = state_;
      delivered_.buttons &= ~held_back_;
    }
    return delivered_;
  }

  // The buttons that went down for the game since it last asked.
  uint16_t TakeGamePresses(uint64_t id) {
    std::lock_guard lock(mutex_);
    if (id == 0 || id != device_.id) {
      return 0;
    }
    Refresh();
    return std::exchange(presses_, uint16_t{0});
  }

  // The same for the app's own screens, as controllers::MenuButton.
  uint32_t TakeMenuPresses() {
    std::lock_guard lock(mutex_);
    Refresh();
    return std::exchange(menu_presses_, 0u);
  }

  // Whether View and Menu have been held together for a second. True once per hold.
  bool TakeSettingsHold() {
    std::lock_guard lock(mutex_);
    Refresh();
    if (!settings_held_ || settings_taken_ || Clock::now() - settings_since_ < kSettingsHold) {
      return false;
    }
    settings_taken_ = true;
    return true;
  }

  // Whether the game sees the controller. Buttons still held when it gets the controller back count
  // only once they have been released.
  void SetGameInput(bool enabled) {
    std::lock_guard lock(mutex_);
    Refresh();
    if (enabled && !game_input_) {
      held_back_ = state_.buttons;
    }
    game_input_ = enabled;
    presses_ = 0;
  }

  // Whether the app is in front. Away from it everything is released, because iOS does not say what
  // is let go of meanwhile; buttons still held on return count only once they have been released.
  void SetActive(bool active) {
    std::lock_guard lock(mutex_);
    if (active == active_) {
      return;
    }
    active_ = active;
    log_now_ = true;
    Release();
    if (active) {
      Refresh();
      held_back_ = state_.buttons;
      presses_ = 0;
      menu_presses_ = 0;
    }
  }

  // A line for the log when one is due: at the start, on a change (at most 4 a second) and every
  // 5 seconds. Raw is what the controller says now, game what the game last got. The last event is
  // added when it disagrees with the controller, which is how a lost event shows. Empty otherwise.
  std::string TakeLogLine() {
    std::lock_guard lock(mutex_);
    if (device_.id == 0) {
      return {};
    }
    Refresh();
    const auto now = Clock::now();
    const bool changed = Differs(state_, logged_raw_) || Differs(delivered_, logged_game_);
    if (!log_now_ && !(changed && now - logged_at_ >= kLogGap) && now - logged_at_ < kLogEvery) {
      return {};
    }
    log_now_ = false;
    logged_at_ = now;
    logged_raw_ = state_;
    logged_game_ = delivered_;
    std::string line = "Pad: raw " + Text(state_) + " | game " + Text(delivered_);
    if (events_ != 0 && Differs(event_state_, state_)) {
      line += " | last event " + Text(event_state_);
    }
    line += " | " + std::to_string(events_) + " events";
    line += !active_ ? ", app away" : !game_input_ ? ", settings open" : "";
    return line;
  }

 private:
  static constexpr uint16_t kSettingsButtons = rex::hid::kPadBack | rex::hid::kPadStart;
  static constexpr auto kSettingsHold = std::chrono::seconds(1);
  static constexpr auto kLogGap = std::chrono::milliseconds(250);
  static constexpr auto kLogEvery = std::chrono::seconds(5);
  static constexpr double kMenuStick = 0.6;  // how far the stick goes to count as a direction

  void Release() {
    state_ = event_state_ = delivered_ = {};
    presses_ = 0;
    menu_ = menu_presses_ = 0;
    settings_held_ = settings_taken_ = false;
  }

  // Reads under the lock, so that an older reading never replaces a newer one.
  void Refresh() {
    if (!active_ || !read_) {
      return;
    }
    const PadState state = read_();
    const uint16_t pressed = state.buttons & ~state_.buttons;
    held_back_ &= state.buttons;
    if (game_input_) {
      presses_ |= pressed & ~held_back_;
    }
    state_ = state;

    const uint32_t menu = MenuButtons(state);
    menu_presses_ |= menu & ~menu_;
    menu_ = menu;

    const bool held = (state.buttons & kSettingsButtons) == kSettingsButtons;
    if (held && !settings_held_) {
      settings_since_ = Clock::now();
    }
    settings_taken_ = settings_taken_ && held;
    settings_held_ = held;
  }

  static uint32_t MenuButtons(const PadState& state) {
    using namespace rex::hid;
    uint32_t menu = 0;
    const auto add = [&](uint16_t bit, uint32_t button) {
      if (state.buttons & bit) {
        menu |= button;
      }
    };
    add(kPadDPadUp, controllers::kUp);
    add(kPadDPadDown, controllers::kDown);
    add(kPadDPadLeft, controllers::kLeft);
    add(kPadDPadRight, controllers::kRight);
    add(kPadA, controllers::kAccept);
    add(kPadB, controllers::kCancel);
    add(kPadStart, controllers::kStart);
    add(kPadX, controllers::kDelete);
    add(kPadY, controllers::kSpace);
    const double x = state.thumb_lx / 32767.0;
    const double y = state.thumb_ly / 32767.0;
    if (std::abs(y) >= std::abs(x)) {
      menu |= y > kMenuStick ? controllers::kUp : y < -kMenuStick ? controllers::kDown : 0;
    } else {
      menu |= x > kMenuStick ? controllers::kRight : x < -kMenuStick ? controllers::kLeft : 0;
    }
    return menu;
  }

  // Whether two states differ by more than the trembling of a stick.
  static bool Differs(const PadState& a, const PadState& b) {
    const auto far = [](int x, int y, int limit) { return std::abs(x - y) > limit; };
    return a.buttons != b.buttons || far(a.left_trigger, b.left_trigger, 12) ||
           far(a.right_trigger, b.right_trigger, 12) || far(a.thumb_lx, b.thumb_lx, 3000) ||
           far(a.thumb_ly, b.thumb_ly, 3000) || far(a.thumb_rx, b.thumb_rx, 3000) ||
           far(a.thumb_ry, b.thumb_ry, 3000);
  }

  static std::string Text(const PadState& s) {
    char text[96];
    std::snprintf(text, sizeof(text), "%04X LT %.2f RT %.2f L %+.3f %+.3f R %+.3f %+.3f", s.buttons,
                  s.left_trigger / 255.0, s.right_trigger / 255.0, s.thumb_lx / 32767.0,
                  s.thumb_ly / 32767.0, s.thumb_rx / 32767.0, s.thumb_ry / 32767.0);
    return text;
  }

  std::mutex mutex_;
  Device device_;
  Read read_;
  PadState state_;            // as last read
  PadState event_state_;      // as read at the last event
  PadState delivered_;        // what the game last got
  uint64_t events_ = 0;
  uint16_t presses_ = 0;      // for the game, since it last asked
  uint16_t held_back_ = 0;    // buttons the game does not see until they are released
  uint32_t menu_ = 0;         // held now, as MenuButton
  uint32_t menu_presses_ = 0;
  bool active_ = true;
  bool game_input_ = true;
  bool settings_held_ = false;
  bool settings_taken_ = false;
  Clock::time_point settings_since_;
  bool log_now_ = false;
  Clock::time_point logged_at_;
  PadState logged_raw_;
  PadState logged_game_;
};
