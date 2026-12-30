// Plays the game's rumble on the phone itself, as the controllers this app is for have no motors.
// Any thread.
#pragma once

#include <cstdint>

namespace vibration {

bool IsSupported();

// What the game last asked of the pad's motors, 0 to 65535. It plays only while enabled and allowed.
void SetMotors(uint16_t low, uint16_t high);

// The player's switch.
void SetEnabled(bool enabled);

// False while the game stands still.
void SetAllowed(bool allowed);

// A short sample, so that the switch can be felt.
void PlaySample();

// Three pulses, half a second each: full strength, a hit in a fight, and the weak rumble of a fall.
void PlayTest();

}  // namespace vibration
