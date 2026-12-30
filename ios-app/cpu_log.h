// A line for the log, about every ten seconds, on how the process used the processor: how many
// cores' worth of time, how much of that on the fast cores, the clock speed the cores ran at and
// how long threads stood ready. For diagnosis only.
#pragma once

#include <mach/mach_time.h>
#include <sys/resource.h>
#include <unistd.h>

#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <string>

#if __has_include(<libproc.h>)
#include <libproc.h>
#else
// The iOS SDK has the structure in <sys/resource.h> but not this declaration.
extern "C" int proc_pid_rusage(int pid, int flavor, rusage_info_t* buffer);
#endif

class CpuLog {
 public:
  // Call every frame. Empty except when a line is due.
  std::string Poll() {
    const uint64_t now = mach_absolute_time();
    if (taken_ && Seconds(now - at_) < kEverySeconds) {
      return {};
    }
    rusage_info_current usage = {};
    if (proc_pid_rusage(getpid(), RUSAGE_INFO_CURRENT, reinterpret_cast<rusage_info_t*>(&usage))) {
      return {};
    }
    const Sample sample{
        .busy = Seconds(usage.ri_user_time + usage.ri_system_time),
        .busy_fast = Seconds(usage.ri_user_ptime + usage.ri_system_ptime),
        .runnable = Seconds(usage.ri_runnable_time),
        .cycles = double(usage.ri_cycles),
        .cycles_fast = double(usage.ri_pcycles),
    };
    const double wall = Seconds(now - at_);
    const Sample before = last_;
    const bool first = !taken_;
    last_ = sample;
    at_ = now;
    taken_ = true;
    if (first || wall <= 0) {
      return {};  // the first reading is only what later ones are compared with
    }

    const double busy = sample.busy - before.busy;
    const double fast = sample.busy_fast - before.busy_fast;
    const double slow = busy - fast;
    const double fast_cycles = sample.cycles_fast - before.cycles_fast;
    const double slow_cycles = sample.cycles - before.cycles - fast_cycles;
    std::string line = Format("Cpu: %.2f cores busy over %.0f s", busy / wall, wall);
    if (sample.busy_fast > 0) {
      line += Format(", %.2f of them fast cores", fast / wall);
    }
    // Cycles by time gives the average clock speed while the cores worked.
    if (fast > 0.01 && fast_cycles > 0) {
      line += Format(", fast cores at %.2f GHz", fast_cycles / fast / 1e9);
    }
    if (slow > 0.01 && slow_cycles > 0) {
      line += Format(", slow cores at %.2f GHz", slow_cycles / slow / 1e9);
    }
    if (sample.runnable > 0) {
      // The system counts a running thread as ready too, so waiting is what exceeds "busy".
      line += Format(", threads ready or running %.2f s per second",
                     (sample.runnable - before.runnable) / wall);
    }
    return line;
  }

 private:
  struct Sample {
    double busy = 0;
    double busy_fast = 0;
    double runnable = 0;
    double cycles = 0;
    double cycles_fast = 0;
  };

  static constexpr double kEverySeconds = 10;

  // Mach time units to seconds.
  static double Seconds(uint64_t units) {
    static const double scale = [] {
      mach_timebase_info_data_t base;
      mach_timebase_info(&base);
      return double(base.numer) / double(base.denom) / 1e9;
    }();
    return double(units) * scale;
  }

  __attribute__((format(printf, 1, 2))) static std::string Format(const char* format, ...) {
    char text[160];
    va_list values;
    va_start(values, format);
    std::vsnprintf(text, sizeof(text), format, values);
    va_end(values);
    return text;
  }

  Sample last_;
  uint64_t at_ = 0;
  bool taken_ = false;
};
