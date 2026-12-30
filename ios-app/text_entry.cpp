#include "text_entry.h"

#include <condition_variable>
#include <cstdio>
#include <mutex>

namespace text_entry {
namespace {

std::mutex g_mutex;
std::condition_variable g_changed;
std::optional<Request> g_request;  // waiting to be shown
bool g_shown = false;              // taken by the main thread, not answered yet
bool g_answered = false;
std::optional<std::u16string> g_answer;

}  // namespace

std::optional<std::u16string> Ask(const std::u16string& heading, const std::u16string& text,
                                  std::size_t max_length) {
  std::unique_lock lock(g_mutex);
  if (g_request || g_shown) {
    return std::nullopt;  // one at a time; a second thread that asks keeps its text
  }
  g_request = Request{heading, text, max_length};
  g_answered = false;
  std::fprintf(stderr, "Text entry: the game asks for up to %zu characters\n", max_length);
  g_changed.wait(lock, [] { return g_answered; });
  g_answered = false;
  std::fprintf(stderr, "Text entry: %s\n", g_answer ? "answered" : "cancelled");
  return std::move(g_answer);
}

std::optional<Request> Take() {
  std::lock_guard lock(g_mutex);
  if (!g_request) {
    return std::nullopt;
  }
  std::optional<Request> request = std::move(g_request);
  g_request.reset();
  g_shown = true;
  return request;
}

void Finish(std::optional<std::u16string> answer) {
  {
    std::lock_guard lock(g_mutex);
    if (!g_shown) {
      return;
    }
    g_answer = std::move(answer);
    g_shown = false;
    g_answered = true;
  }
  g_changed.notify_all();
}

}  // namespace text_entry
