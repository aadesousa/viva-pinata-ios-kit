// Text entry with the controller, for when the game opens the Xbox keyboard (naming a piñata or a
// garden). The game's thread asks and waits; the app's main thread shows the keys
// (text_entry_view.h). Plain C++, so that it can also be tested on Linux (tests/text_entry_test.cpp).
#pragma once

#include <cstddef>
#include <cstdint>
#include <optional>
#include <string>
#include <string_view>

#include "controllers.h"

namespace text_entry {

struct Request {
  std::u16string heading;
  std::u16string text;
  std::size_t max_length = 0;
};

// Game thread. Waits until the player has finished; nothing means "leave the text as it is".
// This is the viva::TextPrompt of game_fixes.h.
std::optional<std::u16string> Ask(const std::u16string& heading, const std::u16string& text,
                                  std::size_t max_length);

// Main thread: the request that is waiting, once.
std::optional<Request> Take();

// Main thread: answers the request that Take() returned.
void Finish(std::optional<std::u16string> answer);

// The keys and what the controller does with them. Four rows of ten characters and a row of six
// wider keys. Direction pad or left stick: move, around the edges too. A: the chosen key.
// X: delete. Y: space. Menu: done. B: cancel.
class Model {
 public:
  static constexpr int kColumns = 10;
  static constexpr int kCharacterRows = 4;
  static constexpr int kActions = 6;
  enum Action { kShift, kSpace, kDelete, kClear, kCancel, kDone };

  Model(std::u16string text, std::size_t max_length)
      : text_(std::move(text)), max_length_(max_length) {
    if (text_.size() > max_length_) {
      text_.resize(max_length_);
    }
    upper_ = StartsWord();
  }

  static int KeysInRow(int row) { return row < kCharacterRows ? kColumns : kActions; }

  // What a key shows: a character in the case it would type, or the name of an action.
  std::u16string Label(int row, int column) const {
    if (row < kCharacterRows) {
      return std::u16string(1, Character(row, column));
    }
    static constexpr std::u16string_view kNames[kActions] = {u"abc",   u"Space",  u"Delete",
                                                             u"Clear", u"Cancel", u"Done"};
    return column == kShift && !upper_ ? u"ABC" : std::u16string(kNames[column]);
  }

  // Buttons that went down, as controllers::MenuButton.
  void Press(uint32_t buttons) {
    if (finished_) {
      return;
    }
    const int count = KeysInRow(row_);
    if (buttons & controllers::kLeft) {
      column_ = (column_ + count - 1) % count;
    }
    if (buttons & controllers::kRight) {
      column_ = (column_ + 1) % count;
    }
    if (buttons & (controllers::kUp | controllers::kDown)) {
      const int rows = kCharacterRows + 1;
      const int next = (row_ + ((buttons & controllers::kUp) ? rows - 1 : 1)) % rows;
      // Between ten characters and the six keys below them, stay at about the same place.
      if (KeysInRow(next) < KeysInRow(row_)) {
        column_ = column_ * kActions / kColumns;
      } else if (KeysInRow(next) > KeysInRow(row_)) {
        column_ = (column_ * kColumns + kColumns / 2) / kActions;
      }
      row_ = next;
    }
    if (buttons & controllers::kAccept) {
      if (row_ < kCharacterRows) {
        Type(Character(row_, column_));
      } else {
        Act(static_cast<Action>(column_));
      }
    }
    if (buttons & controllers::kDelete) {
      Act(kDelete);
    }
    if (buttons & controllers::kSpace) {
      Act(kSpace);
    }
    if (buttons & controllers::kStart) {
      Act(kDone);
    } else if (buttons & controllers::kCancel) {
      Act(kCancel);
    }
  }

  const std::u16string& text() const { return text_; }
  bool full() const { return text_.size() >= max_length_; }
  int row() const { return row_; }
  int column() const { return column_; }
  bool finished() const { return finished_; }
  // The answer once finished: nothing after Cancel.
  std::optional<std::u16string> answer() const {
    return cancelled_ ? std::nullopt : std::optional<std::u16string>(text_);
  }

 private:
  char16_t Character(int row, int column) const {
    static constexpr std::u16string_view kUpper[kCharacterRows] = {u"ABCDEFGHIJ", u"KLMNOPQRST",
                                                                   u"UVWXYZ'-.!", u"0123456789"};
    const char16_t character = kUpper[row][column];
    return !upper_ && character >= u'A' && character <= u'Z' ? char16_t(character + 32) : character;
  }

  // A capital is offered at the start and after a space.
  bool StartsWord() const { return text_.empty() || text_.back() == u' '; }

  void Type(char16_t character) {
    if (!full()) {
      text_.push_back(character);
      upper_ = StartsWord();
    }
  }

  void Act(Action action) {
    switch (action) {
      case kShift:
        upper_ = !upper_;
        break;
      case kSpace:
        Type(u' ');
        break;
      case kDelete:
        if (!text_.empty()) {
          text_.pop_back();
        }
        upper_ = StartsWord();
        break;
      case kClear:
        text_.clear();
        upper_ = true;
        break;
      case kCancel:
        cancelled_ = true;
        finished_ = true;
        break;
      case kDone:
        finished_ = true;
        break;
    }
  }

  std::u16string text_;
  std::size_t max_length_;
  bool upper_ = true;
  int row_ = 0;
  int column_ = 0;
  bool finished_ = false;
  bool cancelled_ = false;
};

}  // namespace text_entry
