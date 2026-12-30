// A short list of choices for the app's own screens, worked by controller or by touch.
#pragma once

#import <UIKit/UIKit.h>

@interface MenuRow : NSObject
// A row that does something.
+ (instancetype)rowWithTitle:(NSString*)title action:(void (^)(void))action;
// A row with two states, whose names are shown on the right. It remembers its state under `key`.
+ (instancetype)toggleWithTitle:(NSString*)title
                            key:(NSString*)key
                            off:(NSString*)off
                             on:(NSString*)on
                        changed:(void (^)(BOOL on))changed;
@end

@interface MenuList : UIView
- (instancetype)initWithRows:(NSArray<MenuRow*>*)rows;
// Buttons that went down, as controllers::MenuButton. Up and down select, A, left and right choose.
- (void)press:(uint32_t)buttons;
@end

// The settings, for the start screen and for the game.
NSArray<MenuRow*>* SettingsRows(void);

// Gives the running game the settings it can change while it runs.
void ApplySettings(void);
