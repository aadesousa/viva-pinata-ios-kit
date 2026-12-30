// Switches for the game-specific host code in game_fixes.cpp.
#pragma once

#include <cstddef>
#include <optional>
#include <string>

namespace viva {

// Leaves out the films that the game plays between its start and the "Press START" screen: the
// Microsoft Game Studios logo, the Rare logo and the opening film. Set it before the game starts.
void SetSkipIntros(bool skip);

// Asks the player for a line of text when the game opens the Xbox keyboard (to name a piñata or a
// garden). It gets the game's heading, the text so far and the longest text allowed, runs on the
// game's thread, and returns the new text, or nothing to keep the text as it is. Without one the
// game's text stays as it is. Set it before the game starts.
using TextPrompt = std::optional<std::u16string> (*)(const std::u16string& heading,
                                                     const std::u16string& text,
                                                     std::size_t max_length);
void SetTextPrompt(TextPrompt prompt);

}  // namespace viva
