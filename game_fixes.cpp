// Host code for Viva Pinata, default.xex 0.0.0.1 (title 4D5307F2, media 690B3287). Part of the
// iPhone app and of the Linux test build. viva_manifest.toml places the one function that is
// called from the middle of a translated function; game_fixes.h has the switches for the app.
//
// Two fixes cure the same thing. On the console some loops poll with no pause but a processor
// hint. Translated, such a loop keeps one core fully busy: the phone gets hot and the threads that
// do real work get less time. The other fixes are the films before the title screen, the Xbox
// keyboard and the direction pad in the game's flower menus.

#include "viva_pch.h"

#include "game_fixes.h"

#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstdlib>
#include <string>
#include <thread>

#include <rex/kernel/object/kernel_thread.h>

namespace {

// The pause of a loop that polls. Call Next() each time the loop is about to look again.
//
// A wait starts cheap and gets lazier the longer it lasts:
//   up to kSpinFor      only the rest of the time slice is given away, so a short wait stays short;
//   up to kNapsFor      short naps;
//   after that          long naps, which cost a few percent of a core at most.
// The loop's own work between two calls takes microseconds. A longer gap therefore means the
// thread was doing something else, and the wait starts again from the cheap end.
class PollingPause {
 public:
  void Next() {
    const Clock::time_point now = Clock::now();
    if (!waiting_ || now - left_ > kFreshAfter) {
      waiting_ = true;
      began_ = now;
    }
    const Clock::duration waited = now - began_;
    // The runtime's own sleep, and its check, end the thread when the game is being shut down.
    // A plain sleep would leave a thread in such a loop running for ever.
    if (waited < kSpinFor) {
      rex::kernel::KernelThread::CheckStop();
      std::this_thread::yield();
    } else if (waited < kNapsFor) {
      rex::kernel::KernelThread::SleepFor(kShortNap);
    } else {
      rex::kernel::KernelThread::SleepFor(kLongNap);
    }
    left_ = Clock::now();
  }

  // The loop got what it waited for.
  void Over() { waiting_ = false; }

 private:
  using Clock = std::chrono::steady_clock;
  static constexpr Clock::duration kSpinFor = std::chrono::microseconds(250);
  static constexpr Clock::duration kNapsFor = std::chrono::milliseconds(3);
  static constexpr std::chrono::microseconds kShortNap{100};
  static constexpr std::chrono::microseconds kLongNap{900};
  static constexpr Clock::duration kFreshAfter = std::chrono::milliseconds(2);

  bool waiting_ = false;
  Clock::time_point began_{};
  Clock::time_point left_{};
};

std::atomic<bool> g_skip_intros{false};
std::atomic<viva::TextPrompt> g_text_prompt{nullptr};
// When a flower menu last ran its once-a-frame function, by NowMs(); 0 for never.
std::atomic<int64_t> g_flower_menu_at{0};

int64_t NowMs() {
  using namespace std::chrono;
  return duration_cast<milliseconds>(steady_clock::now().time_since_epoch()).count() + 1;
}

// A text of 16-bit characters in the game's memory, up to its closing zero. Address 0 is no text.
// (The parameter must be called base: the REX_LOAD macros use that name.)
std::u16string LoadText(u8* base, uint32_t address) {
  constexpr std::size_t kLongest = 1024;
  std::u16string text;
  if (address == 0) {
    return text;
  }
  for (; text.size() < kLongest; address += 2) {
    const char16_t character = REX_LOAD_U16(address);
    if (character == 0) {
      break;
    }
    text.push_back(character);
  }
  return text;
}

}  // namespace

// Direct3D waits for the GPU. The library calls sub_82457560 in a loop with its wait record in r3;
// the answer in r3 is 1 for "not yet" and 0 for "done". Its own pause is a processor hint, of
// which nothing is left after translation. Both the game's main thread and its rendering thread
// spend most of every frame in this wait.
REX_EXTERN(__imp__sub_82457560);
REX_HOOK_RAW(sub_82457560) {
  thread_local PollingPause pause;
  __imp__sub_82457560(ctx, base);
  if (ctx.r3.u32 != 0) {
    pause.Next();
  } else {
    pause.Over();
  }
}

// The rendering thread (sub_823AEC50) polls a ring of draw commands that the game thread fills and
// never waits when the ring is empty, which kept a whole core busy. The manifest calls this where
// the loop compares the ring's read and write positions; an empty ring now pauses.
void VivaRenderRingPoll(PPCRegister& write_position, PPCRegister& read_position) {
  thread_local PollingPause pause;
  if (write_position.u32 == read_position.u32) {
    pause.Next();
  } else {
    pause.Over();
  }
}

// The game's flower menus (main menu, garden menus, pause, tools, shops) are steered with the left
// stick alone; the direction pad does nothing in them. sub_82450088 runs once a frame for an open
// flower menu and at no other time, and sub_826B8590 is the game's one call to XInputGetState
// (r4 the state: buttons at 4, left stick at 8 and 10). While a flower menu is open, a direction
// pad press reaches the game as the left stick pushed that way, unless the stick itself is in use.
// With no menu open nothing changes, so the direction pad keeps its jobs in the garden.
REX_EXTERN(__imp__sub_82450088);
REX_HOOK_RAW(sub_82450088) {
  g_flower_menu_at.store(NowMs());
  __imp__sub_82450088(ctx, base);
}

REX_EXTERN(__imp__sub_826B8590);
REX_HOOK_RAW(sub_826B8590) {
  constexpr int64_t kMenuOpenMs = 120;  // a menu that ran this recently is open
  constexpr uint16_t kUp = 1, kDown = 2, kLeft = 4, kRight = 8;
  constexpr int kStickInUse = 8000;
  const uint32_t state = ctx.r4.u32;
  __imp__sub_826B8590(ctx, base);
  const int64_t menu_at = g_flower_menu_at.load();
  if (ctx.r3.u32 != 0 || state == 0 || menu_at == 0 || NowMs() - menu_at > kMenuOpenMs) {
    return;
  }
  const uint16_t buttons = REX_LOAD_U16(state + 4);
  const int x = static_cast<int16_t>(REX_LOAD_U16(state + 8));
  const int y = static_cast<int16_t>(REX_LOAD_U16(state + 10));
  if ((buttons & (kUp | kDown | kLeft | kRight)) == 0 || std::abs(x) > kStickInUse ||
      std::abs(y) > kStickInUse) {
    return;
  }
  const int16_t pad_x = (buttons & kRight ? 32767 : 0) - (buttons & kLeft ? 32767 : 0);
  const int16_t pad_y = (buttons & kUp ? 32767 : 0) - (buttons & kDown ? 32767 : 0);
  REX_STORE_U16(state + 4, static_cast<uint16_t>(buttons & ~(kUp | kDown | kLeft | kRight)));
  REX_STORE_U16(state + 8, static_cast<uint16_t>(pad_x));
  REX_STORE_U16(state + 10, static_cast<uint16_t>(pad_y));
}

void viva::SetSkipIntros(bool skip) {
  g_skip_intros.store(skip);
}

void viva::SetTextPrompt(TextPrompt prompt) {
  g_text_prompt.store(prompt);
}

// sub_826B3430 is the game's way to XamShowKeyboardUI (r5 the text so far, r6 heading, r7
// description, r8 the buffer for the answer, r9 its length in characters). The runtime's own
// keyboard window cannot be worked with a controller, so it runs in the mode that answers at once
// with the text so far. The host asks the player first; what they enter is put into the answer
// buffer and passed as "the text so far", which the runtime then copies onto itself.
REX_EXTERN(__imp__sub_826B3430);
REX_HOOK_RAW(sub_826B3430) {
  const uint32_t buffer = ctx.r8.u32;
  const uint32_t length = ctx.r9.u32;
  if (const viva::TextPrompt prompt = g_text_prompt.load(); prompt && buffer != 0 && length > 1) {
    std::u16string heading = LoadText(base, ctx.r6.u32);
    if (heading.empty()) {
      heading = LoadText(base, ctx.r7.u32);
    }
    if (const auto answer = prompt(heading, LoadText(base, ctx.r5.u32), length - 1)) {
      uint32_t address = buffer;
      for (std::size_t i = 0; i < answer->size() && i < length - 1; ++i, address += 2) {
        REX_STORE_U16(address, (*answer)[i]);
      }
      REX_STORE_U16(address, 0);
      ctx.r5.u64 = buffer;
    }
  }
  __imp__sub_826B3430(ctx, base);
}

// The films before the "Press START" screen are played by one thread of their own (sub_82100DE0),
// while the game thread waits for it: two logos with sub_82101080 (a film already in memory), then
// the opening film with sub_82101218 (a film by name). Both return 0 when their film has ended, and
// nothing else calls them. With the films switched off they return at once, so the thread still
// loads and frees what it would, and the game goes on to its title screen as after the last film.
REX_EXTERN(__imp__sub_82101080);
REX_HOOK_RAW(sub_82101080) {
  if (g_skip_intros.load()) {
    ctx.r3.u64 = 0;
    return;
  }
  __imp__sub_82101080(ctx, base);
}

REX_EXTERN(__imp__sub_82101218);
REX_HOOK_RAW(sub_82101218) {
  if (g_skip_intros.load()) {
    ctx.r3.u64 = 0;
    return;
  }
  __imp__sub_82101218(ctx, base);
}
