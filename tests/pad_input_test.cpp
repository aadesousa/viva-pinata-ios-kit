// Runs PadInput against a made-up controller that can lose its change events. With OLD_CODE set to
// the file made by run.sh, runs the lost-event cases against the code before PadInput as well.
#include <cstdio>
#include <expected>
#include <string>
#include <thread>

#include <rex/hid/input_driver.h>

#include "../ios-app/pad_input.h"

using namespace rex;
using namespace rex::hid;

#ifdef OLD_CODE
#include <atomic>
namespace old_code {
#include OLD_CODE
}
#endif

namespace {

int g_failures = 0;

void Check(bool passed, const char* what) {
  std::printf("%s  %s\n", passed ? "ok  " : "FAIL", what);
  g_failures += !passed;
}

void Wait(int ms) { std::this_thread::sleep_for(std::chrono::milliseconds(ms)); }

// The value changes always; whether the app hears of it is up to the test.
struct FakePad {
  PadState now;
  PadInput pad;
  FakePad() { pad.SetDevice(1, "Fake", [this] { return now; }); }
  void Change(PadState state, bool event = true) {
    now = state;
    if (event) {
      pad.Event(1);
    }
  }
  PadState Game() { return pad.GameState(1).value_or(PadState{}); }
};

PadState Buttons(u16 buttons) {
  PadState s;
  s.buttons = buttons;
  return s;
}

PadState Walking() {
  PadState s;
  s.thumb_ly = 32767;
  s.left_trigger = 255;
  s.buttons = kPadX;
  return s;
}

bool Still(const PadState& s) {
  return s.buttons == 0 && s.left_trigger == 0 && s.right_trigger == 0 && s.thumb_lx == 0 &&
         s.thumb_ly == 0 && s.thumb_rx == 0 && s.thumb_ry == 0;
}

void LostEvents() {
#ifdef OLD_CODE
  {
    old_code::ThePad().device = 1;
    old_code::Driver driver;
    old_code::Publish(1, Walking());
    // The stick and LT are let go, and that event is lost: nothing calls Publish.
    const PadState stuck = *driver.GetDeviceState(PadDeviceID{1});
    Check(stuck.thumb_ly == 32767 && stuck.left_trigger == 255 && stuck.buttons == kPadX,
          "OLD code: after a lost last event stick, LT and X stay held");
  }
#endif
  FakePad f;
  f.Change(Walking());
  Check(f.Game().thumb_ly == 32767 && f.Game().left_trigger == 255, "new code: held while held");
  f.Change({}, false);
  Check(Still(f.Game()), "new code: after a lost last event everything is released");
  f.Change(Walking(), false);
  Check(f.Game().thumb_ly == 32767, "new code: a lost first event does not matter either");
}

void ShortPress() {
  FakePad f;
  f.Game();
  f.Change(Buttons(kPadA));
  f.Change({});
  Check(f.Game().buttons == 0 && f.pad.TakeGamePresses(1) == kPadA,
        "a press between two questions is reported once");
  Check(f.pad.TakeGamePresses(1) == 0, "and only once");
}

void Menus() {
  FakePad f;
  PadState up;
  up.thumb_ly = 30000;
  f.Change(up);
  Check(f.pad.TakeMenuPresses() == controllers::kUp, "the stick counts as a direction");
  Check(f.pad.TakeMenuPresses() == 0, "a held direction does not repeat");
  f.Change({}, false);
  f.pad.TakeMenuPresses();
  f.Change(up, false);
  Check(f.pad.TakeMenuPresses() == controllers::kUp, "and counts again after a release");
}

void Settings() {
  FakePad f;
  f.Change(Buttons(kPadBack | kPadStart));
  Check(!f.pad.TakeSettingsHold(), "View and Menu: not at once");
  Wait(1050);
  Check(f.pad.TakeSettingsHold(), "View and Menu: after a second");
  Check(!f.pad.TakeSettingsHold(), "View and Menu: once per hold");
  f.pad.SetGameInput(false);
  Check(Still(f.Game()), "settings open: the game gets nothing");
  f.Change(Buttons(kPadB));
  f.pad.TakeGamePresses(1);
  f.pad.SetGameInput(true);  // B closed the settings and is still held
  Check(f.Game().buttons == 0 && f.pad.TakeGamePresses(1) == 0, "the closing B is held back");
  f.Change({}, false);
  f.Game();
  f.Change(Buttons(kPadB), false);
  Check(f.Game().buttons == kPadB && f.pad.TakeGamePresses(1) == kPadB,
        "B counts again after its release, without events");
}

void Away() {
  FakePad f;
  f.Change(Walking());
  f.Game();
  f.pad.SetActive(false);
  Check(Still(f.Game()), "app away: everything is released");
  f.pad.Event(1);
  Check(Still(f.Game()) && f.pad.TakeGamePresses(1) == 0 && f.pad.TakeMenuPresses() == 0,
        "app away: later events change nothing");
  f.now = Buttons(kPadA);
  f.pad.SetActive(true);
  Check(f.Game().buttons == 0 && f.pad.TakeMenuPresses() == 0, "back: a held button is held back");
  f.now = {};
  f.Game();
  f.now = Buttons(kPadA);
  Check(f.Game().buttons == kPadA, "back: the next press counts");
}

void Gone() {
  FakePad f;
  f.Change(Walking());
  f.Game();
  f.pad.SetDevice(0, "", {});
  Check(!f.pad.GameState(1) && !f.pad.GameState(0), "controller gone: the game is told so");
  f.pad.Event(1);
  Check(f.pad.TakeMenuPresses() == 0 && f.pad.TakeGamePresses(1) == 0, "and its late event is ignored");
  PadState other;
  f.pad.SetDevice(2, "Other", [&] { return other; });
  Check(Still(*f.pad.GameState(2)) && !f.pad.GameState(1), "a new controller starts released");
}

void Log() {
  FakePad f;
  f.Game();
  const std::string first = f.pad.TakeLogLine();
  Check(!first.empty() && f.pad.TakeLogLine().empty(), "log: at the start, then silent");
  Wait(260);
  f.Change(Walking());
  f.Game();
  const std::string held = f.pad.TakeLogLine();
  Check(!held.empty(), "log: a change");
  f.Change({}, false);
  f.Game();
  Check(f.pad.TakeLogLine().empty(), "log: not more often than 4 times a second");
  Wait(260);
  const std::string lost = f.pad.TakeLogLine();
  Check(lost.find("last event") != std::string::npos, "log: shows a lost event");
  int lines = 0;
  for (int i = 0; i < 52; ++i) {
    Wait(100);
    lines += !f.pad.TakeLogLine().empty();
  }
  Check(lines == 1, "log: every 5 seconds without a change");
  std::printf("%s\n%s\n%s\n", first.c_str(), held.c_str(), lost.c_str());
}

void Threads() {
  FakePad f;
  std::atomic<bool> stop{false};
  std::thread events([&] { while (!stop) f.pad.Event(1); });
  std::thread screens([&] { while (!stop) { f.pad.TakeMenuPresses(); f.pad.TakeLogLine(); } });
  for (int i = 0; i < 200000; ++i) f.Game();
  stop = true;
  events.join();
  screens.join();
  Check(Still(f.Game()), "game, event and screen threads together");
}

}  // namespace

int main() {
  LostEvents();
  ShortPress();
  Menus();
  Settings();
  Away();
  Gone();
  Log();
  Threads();
  std::printf(g_failures ? "%d FAILED\n" : "all passed\n", g_failures);
  return g_failures != 0;
}
