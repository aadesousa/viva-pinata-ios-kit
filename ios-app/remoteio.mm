// The audio driver "remoteio" for the runtime: librexapu-remoteio.dylib, chosen with
// --apu.driver=remoteio. It plays through Apple's output unit for the phone's speaker or
// headphones (the RemoteIO unit).
//
// The runtime's mixer hands out sound one period (256 frames) per call and uses those calls as
// the game's audio clock. The system's output callback asks for varying amounts at varying
// times, so it cannot make those calls. A thread of this driver makes them on a fixed schedule
// and puts the sound into a ring; the output callback only takes from the ring.

#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <Foundation/Foundation.h>

#include <pthread/qos.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cstring>
#include <expected>
#include <format>
#include <memory>
#include <span>
#include <string>
#include <string_view>
#include <thread>
#include <vector>

#include <rex/apu/audio_driver.h>
#include <rex/driver_module.h>
#include <rex/driver_registration.h>
#include <rex/logging/log_category.h>
#include <rex/module.h>

namespace {

using namespace rex;

constexpr u32 kOutputChannels = 2;
constexpr u32 kPeriodFrames = apu::kAudioChannelSamples;
constexpr u32 kRingFrames = 1 << 14;         // a power of two, a third of a second
constexpr u32 kUsualTargetFrames = 6 * kPeriodFrames;  // 32 ms
constexpr u32 kHeadroomFrames = 2 * kPeriodFrames;
constexpr u32 kLargestTargetFrames = kRingFrames / 2;
constexpr int kForgetAfterPeriods = 8;       // a stall longer than this is not made up for
constexpr auto kPeriod = std::chrono::nanoseconds(1'000'000'000LL * kPeriodFrames /
                                                  apu::kAudioSampleRate);
constexpr auto kReportEvery = std::chrono::seconds(5);
constexpr AudioUnitElement kSpeakerBus = 0;

// Stereo frames from one writer (the feeding thread) to one reader (the output callback).
// Neither side waits for the other.
class FrameRing {
 public:
  void Clear() {
    written_.store(0);
    taken_.store(0);
  }

  u32 Held() const { return u32(written_.load(std::memory_order_acquire) - taken_.load()); }

  // Writer. The caller has made sure there is room.
  void Put(const f32* frames, u32 count) {
    const u64 at = written_.load(std::memory_order_relaxed);
    for (u32 i = 0; i < count * kOutputChannels; ++i) {
      samples_[(at * kOutputChannels + i) % samples_.size()] = frames[i];
    }
    written_.store(at + count, std::memory_order_release);
  }

  // Reader. Returns how many frames it could give; the rest of `to` is left alone.
  u32 Take(f32* to, u32 count) {
    const u64 at = taken_.load(std::memory_order_relaxed);
    const u32 have = u32(written_.load(std::memory_order_acquire) - at);
    const u32 give = std::min(count, have);
    for (u32 i = 0; i < give * kOutputChannels; ++i) {
      to[i] = samples_[(at * kOutputChannels + i) % samples_.size()];
    }
    taken_.store(at + give, std::memory_order_release);
    return give;
  }

 private:
  std::array<f32, size_t(kRingFrames) * kOutputChannels> samples_{};
  std::atomic<u64> written_{0};
  std::atomic<u64> taken_{0};
};

std::string Describe(NSError* error) {
  return error ? std::string(error.localizedDescription.UTF8String) : std::string("no reason given");
}

class RemoteIODriver final : public apu::IAudioDriver {
 public:
  ~RemoteIODriver() override { CloseDevice(); }

  std::string_view GetName() const override { return "remoteio"; }
  Result<void> Initialize(IDriverContext&) override { return Ok(); }
  void Shutdown() override { CloseDevice(); }

  Result<u32> OpenDevice(u32, apu::AudioFill fill) override {
    CloseDevice();
    ask_game_ = std::move(fill);
    ring_.Clear();
    short_callbacks_.store(0);
    biggest_ask_.store(0);
    target_.store(kUsualTargetFrames);

    if (auto opened = OpenUnit(); !opened) {
      CloseDevice();
      return std::unexpected(opened.error());
    }
    // Sound for the first requests, so that playing does not begin with a gap.
    while (ring_.Held() < target_.load()) {
      FeedOnePeriod();
    }
    feeding_.store(true);
    feeder_ = std::thread([this] { Feed(); });
    if (const OSStatus status = AudioOutputUnitStart(output_); status != noErr) {
      CloseDevice();
      return Err<u32>(ErrorCategory::kPlatform, "the audio output did not start", status);
    }
    REXAPU_INFO("remoteio: playing at {} Hz, {} channels", apu::kAudioSampleRate, kOutputChannels);
    return kOutputChannels;
  }

  void CloseDevice() override {
    if (output_) {
      // After the stop no output callback runs any more.
      AudioOutputUnitStop(output_);
      AudioUnitUninitialize(output_);
      AudioComponentInstanceDispose(output_);
      output_ = nullptr;
    }
    feeding_.store(false);
    if (feeder_.joinable()) {
      feeder_.join();  // the only caller of ask_game_ is gone after this
    }
    ask_game_ = nullptr;
    if (const u64 total = short_callbacks_.exchange(0)) {
      REXAPU_INFO("remoteio: closed; {} output requests found too little sound", total);
    }
  }

  bool IsDeviceLost() const override {
    if (!output_) {
      return false;
    }
    UInt32 is_running = 0;
    UInt32 length = sizeof(is_running);
    const OSStatus status = AudioUnitGetProperty(output_, kAudioOutputUnitProperty_IsRunning,
                                                 kAudioUnitScope_Global, kSpeakerBus, &is_running, &length);
    return status != noErr || is_running == 0;
  }

 private:
  Result<void> OpenUnit() {
    const auto failed = [](const char* step, const std::string& why, int code = 0) {
      return Err(ErrorCategory::kPlatform, std::format("remoteio: {}: {}", step, why), code);
    };
    const auto status_text = [](OSStatus status) { return std::format("error {}", int(status)); };

    @autoreleasepool {
      // "Playback" keeps the sound on when the phone's silent switch is set.
      AVAudioSession* audio = AVAudioSession.sharedInstance;
      NSError* why = nil;
      if (![audio setCategory:AVAudioSessionCategoryPlayback error:&why]) {
        return failed("audio session category", Describe(why), int(why.code));
      }
      if (![audio setPreferredSampleRate:apu::kAudioSampleRate error:&why]) {
        return failed("audio session sample rate", Describe(why), int(why.code));
      }
      if (![audio setActive:YES error:&why]) {
        return failed("audio session activation", Describe(why), int(why.code));
      }
    }

    AudioComponentDescription wanted = {};
    wanted.componentType = kAudioUnitType_Output;
    wanted.componentSubType = kAudioUnitSubType_RemoteIO;
    wanted.componentManufacturer = kAudioUnitManufacturer_Apple;
    const AudioComponent speaker = AudioComponentFindNext(nullptr, &wanted);
    if (speaker == nullptr) {
      return failed("output unit", "the system has none");
    }
    if (const OSStatus status = AudioComponentInstanceNew(speaker, &output_); status != noErr) {
      output_ = nullptr;
      return failed("output unit creation", status_text(status), status);
    }

    AudioStreamBasicDescription format = {};
    format.mSampleRate = apu::kAudioSampleRate;
    format.mFormatID = kAudioFormatLinearPCM;
    format.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked |
                          kAudioFormatFlagsNativeEndian;
    format.mChannelsPerFrame = kOutputChannels;
    format.mBitsPerChannel = 8 * sizeof(f32);
    format.mBytesPerFrame = kOutputChannels * sizeof(f32);
    format.mFramesPerPacket = 1;
    format.mBytesPerPacket = format.mBytesPerFrame;
    // What the app feeds into the output bus.
    if (const OSStatus status =
            AudioUnitSetProperty(output_, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input,
                                 kSpeakerBus, &format, sizeof(format));
        status != noErr) {
      return failed("stream format", status_text(status), status);
    }
    const AURenderCallbackStruct callback = {&RemoteIODriver::OnOutput, this};
    if (const OSStatus status =
            AudioUnitSetProperty(output_, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input,
                                 kSpeakerBus, &callback, sizeof(callback));
        status != noErr) {
      return failed("render callback", status_text(status), status);
    }
    if (const OSStatus status = AudioUnitInitialize(output_); status != noErr) {
      return failed("output unit start-up", status_text(status), status);
    }
    return Ok();
  }

  // The system wants `frames` frames now. Runs on its real-time thread: no waiting, no memory
  // allocation, no lock.
  static OSStatus OnOutput(void* self, AudioUnitRenderActionFlags*, const AudioTimeStamp*, UInt32,
                           UInt32 frames, AudioBufferList* out) {
    const size_t bytes = size_t(frames) * kOutputChannels * sizeof(f32);
    if (!out || out->mNumberBuffers < 1 || !out->mBuffers[0].mData ||
        out->mBuffers[0].mDataByteSize < bytes) {
      return kAudio_ParamError;
    }
    auto* driver = static_cast<RemoteIODriver*>(self);
    f32* to = static_cast<f32*>(out->mBuffers[0].mData);
    const u32 given = driver->ring_.Take(to, frames);
    if (given < frames) {
      std::memset(to + size_t(given) * kOutputChannels, 0, size_t(frames - given) * kOutputChannels * sizeof(f32));
      driver->short_callbacks_.fetch_add(1, std::memory_order_relaxed);
    }
    if (frames > driver->biggest_ask_.load(std::memory_order_relaxed)) {
      driver->biggest_ask_.store(frames, std::memory_order_relaxed);
      // Enough for the largest request plus what arrives late.
      const u32 target = std::clamp(frames + kHeadroomFrames, kUsualTargetFrames, kLargestTargetFrames);
      driver->target_.store(target, std::memory_order_relaxed);
    }
    return noErr;
  }

  void FeedOnePeriod() {
    ask_game_(std::span<f32>(period_), kOutputChannels);
    ring_.Put(period_.data(), kPeriodFrames);
  }

  // The feeding thread: one period per tick of a fixed schedule.
  void Feed() {
    pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
    using Steady = std::chrono::steady_clock;
    const Steady::time_point began = Steady::now();
    Steady::time_point tick = began;
    Steady::time_point report_at = began + kReportEvery;
    u64 reported = 0;
    bool sizes_logged = false;

    while (feeding_.load(std::memory_order_relaxed)) {
      // The next tick comes from the schedule, not from the present time: no drift.
      tick += kPeriod;
      std::this_thread::sleep_until(tick);
      const Steady::time_point now = Steady::now();
      auto late_periods = (now - tick) / kPeriod;
      if (late_periods > kForgetAfterPeriods) {
        tick = now;  // the thread stood still for long: start the schedule again
        late_periods = 0;
      }
      // This tick's period and one for each tick slept through, but never beyond the target.
      const u32 target = target_.load(std::memory_order_relaxed);
      for (auto due = late_periods + 1; due > 0 && ring_.Held() < target; --due) {
        FeedOnePeriod();
      }
      tick += late_periods * kPeriod;
      // Nearly empty all the same (the device ran ahead, or the target grew): one more.
      if (ring_.Held() < kPeriodFrames) {
        FeedOnePeriod();
      }

      if (now < report_at) {
        continue;
      }
      report_at = now + kReportEvery;
      const u64 total = short_callbacks_.load(std::memory_order_relaxed);
      if (total != reported) {
        REXAPU_WARN("remoteio: {} output requests found too little sound in the last {} s",
                    total - reported, kReportEvery.count());
        reported = total;
      }
      if (!sizes_logged && biggest_ask_.load() > 0) {
        sizes_logged = true;
        REXAPU_INFO("remoteio: largest output request {} frames, ring kept at {} frames",
                    biggest_ask_.load(), target_.load());
      }
    }
  }

  AudioUnit output_ = nullptr;
  apu::AudioFill ask_game_;
  FrameRing ring_;
  std::array<f32, size_t(kPeriodFrames) * kOutputChannels> period_{};
  std::thread feeder_;
  std::atomic<bool> feeding_{false};
  std::atomic<u32> target_{kUsualTargetFrames};
  std::atomic<u32> biggest_ask_{0};
  std::atomic<u64> short_callbacks_{0};
};

std::unique_ptr<IDriver> MakeDriver() { return std::make_unique<RemoteIODriver>(); }

// What the runtime finds in this library: one audio driver.
class RemoteIOModule final : public IModule, public IDriverModule {
 public:
  REX_MODULE_SERVES(::rex::IDriverModule)

  std::string_view GetName() const override { return "rexapu-remoteio"; }

  std::span<const DriverRegistration> GetDrivers() const override {
    static constexpr DriverRegistration kDriver{DriverType::kAudio, "remoteio",
                                                GraphicsFamily::kNone, &MakeDriver};
    return {&kDriver, 1};
  }

  Result<void> Connect(IInterfaceFactory&) override { return Ok(); }
  Result<void> Init() override { return Ok(); }
  void Shutdown() override {}
  void Disconnect() override {}

  IInterface* QueryInterface(std::string_view name, u32 version) override {
    return FindModuleInterface<IDriverModule>(*this, name, version);
  }
};

}  // namespace

REX_DECLARE_MODULE(RemoteIOModule)
