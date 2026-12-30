// Tests the controller text entry (ios-app/text_entry.h): the keys, and the hand-over between the
// game's thread and the main thread.
#include <chrono>
#include <cstdio>
#include <thread>

#include "../ios-app/text_entry.h"

using namespace controllers;
using text_entry::Model;

namespace {

int g_failures = 0;

void Check(bool passed, const char* what) {
  std::printf("%s  %s\n", passed ? "ok  " : "FAIL", what);
  g_failures += !passed;
}

// Presses one button after another.
void Press(Model& model, std::initializer_list<uint32_t> buttons) {
  for (const uint32_t button : buttons) {
    model.Press(button);
  }
}

}  // namespace

int main() {
  {
    Model model(u"", 12);
    Check(model.Label(0, 0) == u"A" && model.Label(4, Model::kShift) == u"abc",
          "an empty text starts with capitals");
    Press(model, {kAccept});
    Check(model.text() == u"A" && model.Label(0, 1) == u"b", "after a capital come small letters");
    Press(model, {kRight, kAccept, kSpace, kRight, kAccept});
    Check(model.text() == u"Ab C", "Y is a space, and a capital follows it");
    Press(model, {kDelete, kDelete});
    Check(model.text() == u"Ab" && model.Label(0, 0) == u"a", "X deletes; small letters go on");
    Press(model, {kStart});
    Check(model.finished() && model.answer() == u"Ab", "Menu: done with the text");
    Press(model, {kAccept});
    Check(model.text() == u"Ab", "nothing changes after the end");
  }
  {
    Model model(u"Whirlm 1", 8);
    Check(model.full() && model.Label(0, 0) == u"a", "a text that fills the limit, small letters");
    Press(model, {kAccept});
    Check(model.text() == u"Whirlm 1", "no more than the limit");
    Press(model, {kCancel});
    Check(model.finished() && !model.answer(), "B: cancelled, no answer");
  }
  {
    Model model(u"A much longer name", 6);
    Check(model.text() == u"A much", "a text over the limit is cut");
  }
  {
    Model model(u"Bo", 10);
    Press(model, {kLeft});
    Check(model.row() == 0 && model.column() == 9, "left from the first key goes to the last");
    Press(model, {kRight, kUp});
    Check(model.row() == 4 && model.column() == 0, "up from the top row goes to the wide keys");
    Press(model, {kDown});
    Check(model.row() == 0 && model.column() == 0, "and down again to the top row");
    Press(model, {kDown, kDown, kDown, kAccept});
    Check(model.text() == u"Bo0", "digits");
    Press(model, {kRight, kRight, kRight, kRight, kRight, kRight, kRight, kRight, kRight, kDown});
    Check(model.row() == 4 && model.column() == Model::kDone, "below the last character is Done");
    Press(model, {kUp});
    Check(model.row() == 3 && model.column() == 9, "above Done is the last character again");
    Press(model, {kDown, kLeft, kLeft});
    Check(model.column() == Model::kClear, "left twice from Done is Clear");
    Press(model, {kAccept});
    Check(model.text().empty() && model.Label(0, 0) == u"A", "Clear empties the text");
    Press(model, {kLeft, kLeft, kLeft});
    Check(model.column() == Model::kShift, "Shift is the first wide key");
    Press(model, {kAccept});
    Check(model.Label(0, 0) == u"a" && model.Label(4, 0) == u"ABC", "Shift changes the case");
    Press(model, {kUp, kUp, kRight | kAccept});
    Check(model.text() == u"'" || model.text() == u"v" || model.text() == u"w",
          "a direction and A in one report both count");
    Press(model, {kDown, kDown, kRight, kRight, kRight, kRight, kAccept});
    Check(model.finished() && !model.answer(), "the Cancel key");
  }
  {
    // The game's thread asks; the main thread takes the request a little later and answers.
    std::optional<std::u16string> answer;
    std::thread game([&] { answer = text_entry::Ask(u"Name", u"Whirlm 1", 20); });
    std::optional<text_entry::Request> request;
    for (int i = 0; i < 2000 && !request; ++i) {
      std::this_thread::sleep_for(std::chrono::milliseconds(1));
      request = text_entry::Take();
    }
    Check(request && request->heading == u"Name" && request->text == u"Whirlm 1" &&
              request->max_length == 20,
          "the main thread gets the request");
    Check(!text_entry::Take(), "only once");
    Check(!text_entry::Ask(u"", u"", 5), "a second question meanwhile keeps its text");
    text_entry::Finish(std::u16string(u"Wiggles"));
    game.join();
    Check(answer == u"Wiggles", "the game's thread gets the answer");

    std::thread again([&] { answer = text_entry::Ask(u"Name", u"Wiggles", 20); });
    request.reset();
    for (int i = 0; i < 2000 && !request; ++i) {
      std::this_thread::sleep_for(std::chrono::milliseconds(1));
      request = text_entry::Take();
    }
    text_entry::Finish(std::nullopt);
    again.join();
    Check(request && !answer, "a cancelled request gives no answer");
    text_entry::Finish(std::u16string(u"late"));
    Check(!text_entry::Take(), "an answer without a question is dropped");
  }
  std::printf(g_failures ? "%d FAILED\n" : "all passed\n", g_failures);
  return g_failures != 0;
}
