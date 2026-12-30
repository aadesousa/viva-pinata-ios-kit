// Checks an Xbox 360 disc image for the one revision this app's code was translated from.
// Plain C++, so that it can also be tested on Linux (tools/disc_check_main.cpp).
#pragma once

#include <cstdint>
#include <string>

namespace disc_check {

enum class Result {
  kOk,
  kUnreadable,   // the file cannot be opened or read
  kNotADisc,     // no Xbox 360 game partition, or no default.xex
  kIncomplete,   // the right kind of image, but files reach past its end
  kOtherGame,    // another title
  kOtherEdition, // Viva Piñata, but not the disc this app was made from
};

struct Report {
  Result result = Result::kUnreadable;
  std::string detail;  // for the log
};

Report Check(const std::string& path);

}  // namespace disc_check
