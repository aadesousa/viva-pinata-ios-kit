// Viva Pinata as an iPhone app: start-up, the game's run loop and the end.
//
// SDL owns the real entry point. With SDL_main.h included, main() below is run by SDL inside the
// UIKit application it has set up, on the main thread.

#include <SDL3/SDL_hints.h>
#include <SDL3/SDL_main.h>

#import <UIKit/UIKit.h>

#include <fcntl.h>
#include <unistd.h>

#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <span>
#include <string>
#include <string_view>
#include <vector>

#include <rex/app/title_app.h>
#include <rex/apu/audio_system.h>
#include <rex/cli.h>
#include <rex/kernel/title_exit.h>
#include <rex/platform/native_window.h>
#include <rex/ui/ui_system.h>

#include "viva_init.h"
#include "controllers.h"
#include "cpu_log.h"
#include "game_fixes.h"
#include "gpu_hold.h"
#include "metal_driver.h"
#include "metal_options.h"
#import "overlay_view.h"
#include "preferences.h"
#include "start_screen.h"
#include "text_entry.h"

namespace {

constexpr char kGameName[] = "Viva Pinata";
constexpr auto kAudioLookEvery = std::chrono::seconds(5);

std::string Utf8(NSString* text) { return text ? std::string(text.UTF8String) : std::string(); }

// One log file in Documents, where the Files app shows it. The log of the session before is kept
// under a second name. Everything any code writes to stdout or stderr ends up in the file.
std::string OpenLog(NSString* documents) {
  NSString* log = [documents stringByAppendingPathComponent:@"viva-pinata.log"];
  NSString* older = [documents stringByAppendingPathComponent:@"viva-pinata.old.log"];
  rename(log.fileSystemRepresentation, older.fileSystemRepresentation);  // replaces an older one
  const int file = open(log.fileSystemRepresentation, O_WRONLY | O_CREAT | O_APPEND, 0644);
  if (file < 0) {
    return Utf8(log);  // the app works without a log
  }
  dup2(file, STDOUT_FILENO);
  dup2(file, STDERR_FILENO);
  close(file);
  // A line is in the file as soon as it is complete.
  setvbuf(stdout, nullptr, _IOLBF, 0);
  setvbuf(stderr, nullptr, _IOLBF, 0);
  return Utf8(log);
}

class VivaApp final : public rex::app::TitleApp {
 public:
  VivaApp() : TitleApp("viva", kPPCImageConfig) {}

  // What went wrong, for the player. Empty when nothing did.
  const std::string& Problem() const { return problem_; }
  void SetProblem(std::string_view text) {
    if (problem_.empty()) {
      problem_ = text;
    }
  }

 protected:
  void OnRegisterModules(std::vector<rex::IModule*>& modules) override {
    TitleApp::OnRegisterModules(modules);
    modules.push_back(&controllers::InputModule());
  }

  // The runtime would open a message window here, which a controller cannot close. The message
  // goes to the log, and the app's own error screen shows it after the shutdown.
  void ReportError(std::string_view message) override {
    rex::app::App::ReportError(message);
    SetProblem(message);
  }

  void OnTitleExit(rex::kernel::TitleExitReason reason) override {
    const std::string_view name = rex::kernel::GetTitleExitReasonName(reason);
    std::fprintf(stderr, "App: the game ended by itself (%.*s)\n", int(name.size()), name.data());
    if (reason == rex::kernel::TitleExitReason::kTitleDataError) {
      SetProblem("The game could not read its data from the disc image.");
    } else if (reason == rex::kernel::TitleExitReason::kBugCheck) {
      SetProblem("The game stopped with a system error.");
    }
    rex::app::RequestShutdown(0);
  }

 private:
  std::string problem_;
};

// The runtime's settings for the phone, then whatever the process was started with, so that a
// developer can override any of them.
std::vector<std::string> Settings(const std::string& documents, const std::string& image,
                                  const std::string& log, int argc, char** argv) {
  const bool metal = [NSFileManager.defaultManager fileExistsAtPath:metal_driver::Path()];
  std::fprintf(stderr, "App: graphics driver %s\n", metal ? "metal" : "vulkan");

  std::vector<std::string> settings = {
      "--app.root=" + documents,          // saves and settings, visible in the Files app
      "--title.game_root=" + image,       // the game reads its files from the image
      "--log.file_name=" + log,
      "--log.console=false",              // stdout already ends in the same file
      "--ui.sdl.high_pixel_density=false",  // a window in points keeps the GPU load down
      "--apu.driver=remoteio",            // remoteio.mm
      "--hid.drivers=gamecontroller",     // controllers.mm
      "--hid.shared_pads=true",           // one pad serves whichever player the game asks for
      "--kernel.headless=true",           // system dialogs answer with their default
      std::string("--gpu.driver=") + (metal ? "metal" : "vulkan"),
  };
  for (int i = 1; i < argc; ++i) {
    settings.push_back(argv[i]);
  }
  return settings;
}

// Runs the game until it ends. Returns what went wrong, or nothing.
std::string RunGame(const std::string& documents, const std::string& image, const std::string& log,
                    int argc, char** argv) {
  metal_options::Apply(preferences::Get(preferences::kBackgroundShaders));
  const std::vector<std::string> settings = Settings(documents, image, log, argc, argv);
  SDL_SetHint(SDL_HINT_ORIENTATIONS, "LandscapeLeft LandscapeRight");

  // game_fixes.cpp: the films before the title screen, and who answers the game's keyboard.
  const bool skip_intros = preferences::Get(preferences::kSkipIntros);
  std::fprintf(stderr, "App: intro videos are %s\n", skip_intros ? "skipped" : "shown");
  viva::SetSkipIntros(skip_intros);
  viva::SetTextPrompt(text_entry::Ask);

  // Declared before the app: the app refers to its arguments for as long as it lives.
  const rex::CLIArgList arguments = rex::CLIArgList::Parse(std::span<const std::string>(settings));
  VivaApp app;
  OverlayView* overlay = nil;
  if (const auto started = app.Init(arguments); !started) {
    app.SetProblem(started.error().GetDescription());
  } else {
    const auto native = app.GetUI().GetNativeWindow();
    if (native && native->type == rex::NativeWindow::Type::kUIKit && native->window) {
      UIWindow* window = (__bridge UIWindow*)native->window;
      overlay = [[OverlayView alloc] initWithGraphicsSystem:app.GetGraphics()];
      overlay.frame = window.bounds;
      [window addSubview:overlay];  // on top of the game's view
      controllers::KeepPressesFromUIKit(window);
    } else {
      std::fprintf(stderr, "App: no UIKit window, so no overlay\n");
    }

    if (const auto launched = app.LaunchTitle(); !launched) {
      app.SetProblem(launched.error().GetDescription());
    } else {
      using Clock = std::chrono::steady_clock;
      CpuLog cpu_log;
      Clock::time_point audio_look = Clock::now() + kAudioLookEvery;
      unsigned long long underruns_seen = 0;
      while (app.RunFrame()) {
        @autoreleasepool {
          [overlay frame];
        }
        if (const std::string line = cpu_log.Poll(); !line.empty()) {
          std::fprintf(stderr, "%s\n", line.c_str());
        }
        if (Clock::now() >= audio_look) {
          audio_look = Clock::now() + kAudioLookEvery;
          const rex::apu::AudioStats audio = app.GetAudio().GetStats();
          if (audio.underruns > underruns_seen) {
            std::fprintf(stderr,
                         "Audio: %llu periods without sound from the game in %lld s "
                         "(streams %u, queued %u, latency %u us)\n",
                         static_cast<unsigned long long>(audio.underruns) - underruns_seen,
                         static_cast<long long>(kAudioLookEvery.count()), audio.open_streams,
                         audio.queued_frames, audio.latency_us);
          }
          underruns_seen = audio.underruns;
        }
      }
    }
  }
  [overlay removeFromSuperview];
  app.Shutdown();
  return app.Problem();
}

}  // namespace

int main(int argc, char** argv) {
  NSString* documents =
      NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
  const std::string log = OpenLog(documents);

  NSBundle* bundle = NSBundle.mainBundle;
  std::printf("%s %s (build %s), %s\n", kGameName,
              Utf8([bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]).c_str(),
              Utf8([bundle objectForInfoDictionaryKey:@"CFBundleVersion"]).c_str(),
              Utf8(NSProcessInfo.processInfo.operatingSystemVersionString).c_str());

  preferences::RegisterDefaults(metal_options::kBuildWhilePlayingDefault);
  UIApplication.sharedApplication.idleTimerDisabled = YES;  // no dimming or locking while playing
  controllers::Start();
  const std::string image = RunStartScreen();
  gpu_hold::ObserveApp();

  const std::string problem = RunGame(Utf8(documents), image, log, argc, argv);
  if (!problem.empty()) {
    RunErrorScreen(problem, log);
  }
  // Returning is not enough: an iOS app goes on running after main.
  std::fflush(nullptr);
  _Exit(0);
}
