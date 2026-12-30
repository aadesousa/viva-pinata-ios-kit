// Viva Pinata in a window on Linux, to test the translated game without a phone.
// The iPhone app has its own program in ios-app/main.mm.

#include <cstdio>
#include <cstdlib>
#include <optional>
#include <string>

#include <rex/app/title_app.h>

#include "game_fixes.h"
#include "generated/default/viva_init.h"

// input_script.cpp: lets a test script press the buttons of a virtual controller.
void StartScriptedPad();
// test_stats.cpp: where its "stats:" lines get the count of late sound from.
void WatchAudio(const rex::apu::IAudioSystem& audio);

namespace {

// Stands in for the phone's text entry: the game's keyboard is answered with VIVA_TEXT, or left
// as it is when the variable is not set.
std::optional<std::u16string> AnswerFromEnvironment(const std::u16string& heading,
                                                    const std::u16string& text,
                                                    std::size_t max_length) {
  std::fprintf(stderr, "Text prompt: heading %zu characters, text %zu, at most %zu\n",
               heading.size(), text.size(), max_length);
  const char* answer = std::getenv("VIVA_TEXT");
  if (!answer) {
    return std::nullopt;
  }
  // Test names are plain ASCII.
  return std::u16string(answer, answer + std::char_traits<char>::length(answer));
}

class VivaOnLinux final : public rex::app::TitleApp {
 public:
  VivaOnLinux() : TitleApp("viva", kPPCImageConfig) {}

 protected:
  rex::Result<void> OnTitleLaunch(rex::kernel::TitleRuntime& game) override {
    const char* intros = std::getenv("VIVA_INTROS");
    viva::SetSkipIntros(!(intros && std::string(intros) == "1"));
    viva::SetTextPrompt(AnswerFromEnvironment);
    StartScriptedPad();
    WatchAudio(GetAudio());
    return TitleApp::OnTitleLaunch(game);
  }
};

}  // namespace

REX_TITLE_APP(VivaOnLinux)
