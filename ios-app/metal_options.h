// Options for the Metal graphics driver, which reads them from the environment when it starts.
#pragma once

#include <cstdlib>
#include <string>

namespace metal_options {

// Where the settings row "New shaders" starts: the draw waits for its shader. Built in the
// background instead, a shader that is not ready leaves its draws out or wrong for a moment, and
// things flash black or in wrong colours the first time they appear. Waiting is a short pause,
// once for each new shader.
inline constexpr bool kBuildWhilePlayingDefault = false;

// Call once, before the runtime starts. The driver is also told to rebuild, before the first
// picture, everything it saved in earlier sessions. Words a developer put in the variable come
// last and so win.
inline void Apply(bool build_while_playing) {
  constexpr char kVariable[] = "REX_METAL_OPTIONS";
  std::string words = "--async_shader_compilation=";
  words += build_while_playing ? "true" : "false";
  words += " --metal_prebuild_stored_pipelines=true";
  if (const char* given = std::getenv(kVariable); given && *given) {
    words += ' ';
    words += given;
  }
  setenv(kVariable, words.c_str(), 1);
}

}  // namespace metal_options
