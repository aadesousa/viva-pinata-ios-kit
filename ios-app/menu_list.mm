#import "menu_list.h"

#include <cstdio>

#include <rex/settings_registry.h>

#include "controllers.h"
#include "metal_driver.h"
#include "preferences.h"
#include "vibration.h"

@implementation MenuRow {
 @public
  NSString* _title;
  NSString* _key;  // nil for a row without a state
  NSString* _off;
  NSString* _on;
  void (^_action)(void);
  void (^_changed)(BOOL);
}

+ (instancetype)rowWithTitle:(NSString*)title action:(void (^)(void))action {
  MenuRow* row = [[self alloc] init];
  row->_title = title;
  row->_action = [action copy];
  return row;
}

+ (instancetype)toggleWithTitle:(NSString*)title
                            key:(NSString*)key
                            off:(NSString*)off
                             on:(NSString*)on
                        changed:(void (^)(BOOL))changed {
  MenuRow* row = [[self alloc] init];
  row->_title = title;
  row->_key = key;
  row->_off = off;
  row->_on = on;
  row->_changed = [changed copy];
  return row;
}

- (NSString*)value {
  return _key ? (preferences::Get(_key) ? _on : _off) : nil;
}

- (void)choose {
  if (!_key) {
    _action();
    return;
  }
  const BOOL on = !preferences::Get(_key);
  preferences::Set(_key, on);
  if (_changed) {
    _changed(on);
  }
}
@end

// A row that UIKit's focus engine leaves alone: with a controller connected it would otherwise move
// a focus of its own over the rows on the direction pad, beside the app's own selection.
@interface MenuRowControl : UIControl
@end

@implementation MenuRowControl
- (BOOL)canBecomeFocused {
  return NO;
}
@end

@implementation MenuList {
  NSArray<MenuRow*>* _rows;
  NSMutableArray<UIControl*>* _controls;
  NSMutableArray<UILabel*>* _values;
  NSInteger _selected;
}

- (instancetype)initWithRows:(NSArray<MenuRow*>*)rows {
  if (!(self = [super initWithFrame:CGRectZero])) {
    return nil;
  }
  _rows = [rows copy];
  _controls = [NSMutableArray array];
  _values = [NSMutableArray array];
  UIStackView* stack = [[UIStackView alloc] init];
  stack.axis = UILayoutConstraintAxisVertical;
  stack.spacing = 6;
  stack.translatesAutoresizingMaskIntoConstraints = NO;
  [self addSubview:stack];
  for (MenuRow* row in rows) {
    UILabel* title = [[UILabel alloc] init];
    title.text = row->_title;
    title.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
    title.textColor = UIColor.whiteColor;
    UILabel* value = [[UILabel alloc] init];
    value.font = [UIFont systemFontOfSize:17];
    value.textColor = [UIColor colorWithWhite:0.75 alpha:1];
    value.textAlignment = NSTextAlignmentRight;
    UIStackView* line = [[UIStackView alloc] initWithArrangedSubviews:@[ title, value ]];
    line.spacing = 12;
    line.userInteractionEnabled = NO;
    line.translatesAutoresizingMaskIntoConstraints = NO;
    UIControl* control = [[MenuRowControl alloc] init];
    control.tag = NSInteger(_controls.count);
    control.layer.cornerRadius = 9;
    control.isAccessibilityElement = YES;
    control.accessibilityLabel = row->_title;
    control.accessibilityTraits = UIAccessibilityTraitButton;
    [control addTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
    [control addSubview:line];
    [NSLayoutConstraint activateConstraints:@[
      [control.heightAnchor constraintEqualToConstant:40],
      [line.leadingAnchor constraintEqualToAnchor:control.leadingAnchor constant:14],
      [line.trailingAnchor constraintEqualToAnchor:control.trailingAnchor constant:-14],
      [line.centerYAnchor constraintEqualToAnchor:control.centerYAnchor],
    ]];
    [stack addArrangedSubview:control];
    [_controls addObject:control];
    [_values addObject:value];
  }
  [NSLayoutConstraint activateConstraints:@[
    [stack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
    [stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
    [stack.topAnchor constraintEqualToAnchor:self.topAnchor],
    [stack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
  ]];
  [self show];
  return self;
}

- (void)show {
  for (NSInteger i = 0; i < NSInteger(_rows.count); ++i) {
    NSString* value = [_rows[i] value];
    _values[i].text = value;
    _controls[i].accessibilityValue = value;
    _controls[i].backgroundColor = [UIColor colorWithWhite:1 alpha:i == _selected ? 0.26 : 0.07];
  }
}

- (void)choose:(NSInteger)index {
  _selected = index;
  [_rows[index] choose];
  [self show];
}

- (void)tapped:(UIControl*)control {
  [self choose:control.tag];
}

- (void)press:(uint32_t)buttons {
  const NSInteger count = NSInteger(_rows.count);
  if (count == 0) {
    return;
  }
  const NSInteger before = _selected;
  if (buttons & controllers::kUp) {
    _selected = (_selected + count - 1) % count;
  }
  if (buttons & controllers::kDown) {
    _selected = (_selected + 1) % count;
  }
  [self show];
  const bool toggle = (buttons & (controllers::kLeft | controllers::kRight)) && _rows[_selected]->_key;
  const bool choose = (buttons & controllers::kAccept) || toggle;
  std::fprintf(stderr, "Menu: %s -> row %ld of %ld \"%s\"%s\n", controllers::PressNames(buttons).c_str(),
               long(_selected + 1), long(count), _rows[_selected]->_title.UTF8String,
               choose ? ", chosen" : _selected != before ? ", selected" : ", nothing to do");
  if (choose) {
    [self choose:_selected];
  }
}
@end

NSArray<MenuRow*>* SettingsRows(void) {
  NSMutableArray<MenuRow*>* rows = [NSMutableArray array];
  if (vibration::IsSupported()) {
    [rows addObject:[MenuRow toggleWithTitle:@"Vibration (on the phone)"
                                         key:preferences::kVibration
                                         off:@"Off"
                                          on:@"On"
                                     changed:^(BOOL on) {
                                       vibration::SetEnabled(on);
                                       if (on) {
                                         vibration::PlaySample();
                                       }
                                     }]];
    [rows addObject:[MenuRow rowWithTitle:@"Test vibration (strong, medium, weak)"
                                   action:^{ vibration::PlayTest(); }]];
  }
  [rows addObject:[MenuRow toggleWithTitle:@"Skip intro videos (from next start)"
                                       key:preferences::kSkipIntros
                                       off:@"Off"
                                        on:@"On"
                                   changed:nil]];
  void (^apply)(BOOL) = ^(BOOL) { ApplySettings(); };
  [rows addObject:[MenuRow toggleWithTitle:@"Picture"
                                       key:preferences::kFillDisplay
                                       off:@"Original shape"
                                        on:@"Fill the screen"
                                   changed:apply]];
  [rows addObject:[MenuRow toggleWithTitle:@"Performance display"
                                       key:preferences::kPerformanceDisplay
                                       off:@"Off"
                                        on:@"On"
                                   changed:nil]];
  [rows addObject:[MenuRow toggleWithTitle:@"New shaders (from next start)"
                                       key:preferences::kBackgroundShaders
                                       off:@"Wait for them"
                                        on:@"Build while playing"
                                   changed:nil]];
  return rows;
}

void ApplySettings(void) {
  vibration::SetEnabled(preferences::Get(preferences::kVibration));
  const bool fill = preferences::Get(preferences::kFillDisplay);
  if (const auto set_fill = metal_driver::Function<bool (*)(bool)>("RexMetalSetFillDisplay")) {
    set_fill(fill);
    return;
  }
  auto& registry = rex::GetSettingsRegistry();
  constexpr char kLetterbox[] = "gpu.xenos.present_letterbox";
  if (registry.Find(kLetterbox) && !registry.SetText(kLetterbox, fill ? "false" : "true")) {
    std::fprintf(stderr, "Settings: %s was refused\n", kLetterbox);
  }
}
