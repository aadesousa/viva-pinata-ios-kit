// The keys of text_entry.h on the screen.
#pragma once

#import <UIKit/UIKit.h>

#include "text_entry.h"

@interface TextEntryView : UIView
- (instancetype)initWithRequest:(const text_entry::Request&)request;
// Buttons that went down, as controllers::MenuButton.
- (void)press:(uint32_t)buttons;
// Whether the player has finished, and with what (nothing after Cancel).
- (BOOL)finished;
- (std::optional<std::u16string>)answer;
@end
