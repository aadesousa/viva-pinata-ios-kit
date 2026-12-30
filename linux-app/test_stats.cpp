// Frame rate and memory for the Linux test build only; the iOS app does not contain this.
//
// Prints one line to stderr for every 5 seconds of pictures: pictures shown per second, the longest
// gap between two, and the process's memory. Memory is the resident size from /proc, which
// includes the graphics driver's mappings, so it is not the figure iOS will charge the app with.

#include "viva_pch.h"

#include <rex/apu/audio_system.h>

#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstring>

namespace {

std::atomic<const rex::apu::IAudioSystem*> g_audio{nullptr};

// A "VmRSS:   123 kB" line of /proc/self/status, in MB.
long StatusMegabytes(const char* key) {
  long kilobytes = 0;
  if (std::FILE* file = std::fopen("/proc/self/status", "r")) {
    char line[256];
    while (std::fgets(line, sizeof(line), file)) {
      if (std::strncmp(line, key, std::strlen(key)) == 0) {
        std::sscanf(line + std::strlen(key), " %ld", &kilobytes);
        break;
      }
    }
    std::fclose(file);
  }
  return kilobytes / 1024;
}

// Sound frames (5.3 ms each) that the game delivered too late since the last line. Silence in a
// recording without any of these came from the test's own output.
unsigned long long LateSoundFrames() {
  static unsigned long long reported = 0;
  const auto* audio = g_audio.load();
  const unsigned long long total = audio ? audio->GetStats().underruns : 0;
  const unsigned long long late = total - reported;
  reported = total;
  return late;
}

}  // namespace

void WatchAudio(const rex::apu::IAudioSystem& audio) {
  g_audio.store(&audio);
}

// The Direct3D library's swap: the one function that calls VdSwap.
REX_EXTERN(__imp__sub_8246ABF8);
REX_HOOK_RAW(sub_8246ABF8) {
  using Clock = std::chrono::steady_clock;
  static Clock::time_point window_start = Clock::now();
  static Clock::time_point last = window_start;
  static int pictures = 0;
  static double longest = 0;
  __imp__sub_8246ABF8(ctx, base);
  const auto now = Clock::now();
  const double gap = std::chrono::duration<double, std::milli>(now - last).count();
  last = now;
  longest = gap > longest ? gap : longest;
  ++pictures;
  const double seconds = std::chrono::duration<double>(now - window_start).count();
  if (seconds >= 5) {
    std::fprintf(stderr, "stats: %.1f fps, longest frame %.0f ms, resident %ld MB (anonymous %ld MB), late sound %llu\n",
                 pictures / seconds, longest, StatusMegabytes("VmRSS:"), StatusMegabytes("RssAnon:"),
                 LateSoundFrames());
    window_start = now;
    pictures = 0;
    longest = 0;
  }
}
