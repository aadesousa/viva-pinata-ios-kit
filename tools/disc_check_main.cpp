// Runs the app's disc check on Linux:
//   g++ -std=c++20 -o /tmp/disc_check tools/disc_check_main.cpp ios-app/disc_check.cpp -lcrypto
#include <cstdio>

#include "../ios-app/disc_check.h"

int main(int argc, char** argv) {
  for (int i = 1; i < argc; ++i) {
    const auto report = disc_check::Check(argv[i]);
    std::printf("%d %s: %s\n", int(report.result), argv[i], report.detail.c_str());
  }
}
