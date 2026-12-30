// The app's screens outside the game. Both run the main run loop until they are done.
#pragma once

#include <string>

// Finds the game's disc image, shows the settings and waits for Play. Returns the image's path.
std::string RunStartScreen();

// Shows what went wrong and the end of the log. Does not return: the app has to be closed.
[[noreturn]] void RunErrorScreen(const std::string& message, const std::string& log_path);
