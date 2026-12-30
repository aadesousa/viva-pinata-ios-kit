#import "text_entry_view.h"

#include <algorithm>
#include <cstdio>
#include <memory>

namespace {

NSString* Text(const std::u16string& text) {
  return [NSString stringWithCharacters:reinterpret_cast<const unichar*>(text.data())
                                 length:text.size()];
}

}  // namespace

@implementation TextEntryView {
  std::unique_ptr<text_entry::Model> _model;
  UIView* _panel;
  UILabel* _heading;
  UILabel* _field;
  UILabel* _hint;
  NSMutableArray<NSMutableArray<UILabel*>*>* _keys;
}

- (instancetype)initWithRequest:(const text_entry::Request&)request {
  if (!(self = [super initWithFrame:CGRectZero])) {
    return nil;
  }
  _model = std::make_unique<text_entry::Model>(request.text, request.max_length);
  self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.75];
  self.userInteractionEnabled = NO;

  _panel = [[UIView alloc] init];
  [self addSubview:_panel];
  _heading = [[UILabel alloc] init];
  _heading.text = request.heading.empty() ? @"Enter a name" : Text(request.heading);
  _heading.textColor = [UIColor colorWithWhite:0.98 alpha:1];
  _heading.textAlignment = NSTextAlignmentCenter;
  _heading.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
  _heading.adjustsFontSizeToFitWidth = YES;
  _field = [[UILabel alloc] init];
  _field.backgroundColor = [UIColor colorWithWhite:0.98 alpha:1];
  _field.textColor = UIColor.blackColor;
  _field.textAlignment = NSTextAlignmentCenter;
  _field.font = [UIFont systemFontOfSize:22 weight:UIFontWeightMedium];
  _field.adjustsFontSizeToFitWidth = YES;
  _field.layer.cornerRadius = 8;
  _field.clipsToBounds = YES;
  _hint = [[UILabel alloc] init];
  _hint.text = @"A type   X delete   Y space   Menu done   B cancel";
  _hint.textColor = [UIColor colorWithWhite:0.80 alpha:1];
  _hint.textAlignment = NSTextAlignmentCenter;
  _hint.font = [UIFont systemFontOfSize:14 weight:UIFontWeightRegular];
  _hint.adjustsFontSizeToFitWidth = YES;
  for (UIView* view in @[ _heading, _field, _hint ]) {
    [_panel addSubview:view];
  }

  _keys = [NSMutableArray array];
  for (int row = 0; row <= text_entry::Model::kCharacterRows; ++row) {
    NSMutableArray<UILabel*>* labels = [NSMutableArray array];
    for (int column = 0; column < text_entry::Model::KeysInRow(row); ++column) {
      UILabel* key = [[UILabel alloc] init];
      key.textAlignment = NSTextAlignmentCenter;
      key.font = [UIFont systemFontOfSize:row < text_entry::Model::kCharacterRows ? 20 : 15
                                   weight:UIFontWeightSemibold];
      key.adjustsFontSizeToFitWidth = YES;
      key.layer.cornerRadius = 7;
      key.clipsToBounds = YES;
      [_panel addSubview:key];
      [labels addObject:key];
    }
    [_keys addObject:labels];
  }
  [self show];
  return self;
}

- (void)layoutSubviews {
  [super layoutSubviews];
  const CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.safeAreaInsets);
  const CGFloat width = std::min<CGFloat>(560, CGRectGetWidth(safe) - 24);
  const CGFloat gap = 5;
  const CGFloat rows = _keys.count;
  const CGFloat fixed = 30 + 44 + 24 + (rows + 2) * gap;
  const CGFloat key = std::clamp<CGFloat>((CGRectGetHeight(safe) - 16 - fixed) / rows, 20, 40);
  const CGFloat height = fixed + rows * key;
  _panel.frame = CGRectMake(CGRectGetMidX(safe) - width / 2, CGRectGetMidY(safe) - height / 2, width,
                            height);
  CGFloat y = 0;
  _heading.frame = CGRectMake(0, y, width, 30);
  y += 30 + gap;
  _field.frame = CGRectMake(0, y, width, 44);
  y += 44 + gap;
  for (NSUInteger row = 0; row < _keys.count; ++row) {
    const NSUInteger count = _keys[row].count;
    const CGFloat each = (width - (count - 1) * gap) / count;
    for (NSUInteger column = 0; column < count; ++column) {
      _keys[row][column].frame = CGRectMake(column * (each + gap), y, each, key);
    }
    y += key + gap;
  }
  _hint.frame = CGRectMake(0, y, width, 24);
}

- (void)show {
  _field.text = [Text(_model->text()) stringByAppendingString:_model->full() ? @"" : @"_"];
  for (NSUInteger row = 0; row < _keys.count; ++row) {
    for (NSUInteger column = 0; column < _keys[row].count; ++column) {
      UILabel* key = _keys[row][column];
      key.text = Text(_model->Label(int(row), int(column)));
      const BOOL selected = int(row) == _model->row() && int(column) == _model->column();
      key.backgroundColor = selected ? [UIColor colorWithRed:1.0 green:0.82 blue:0.12 alpha:1]
                                     : [UIColor colorWithWhite:0.22 alpha:1];
      key.textColor = selected ? UIColor.blackColor : [UIColor colorWithWhite:0.98 alpha:1];
    }
  }
}

- (void)press:(uint32_t)buttons {
  _model->Press(buttons);
  std::fprintf(stderr, "Text entry: %s -> key row %d column %d, text of %zu%s\n",
               controllers::PressNames(buttons).c_str(), _model->row() + 1, _model->column() + 1,
               _model->text().size(), _model->finished() ? ", finished" : "");
  [self show];
}

- (BOOL)finished {
  return _model->finished();
}

- (std::optional<std::u16string>)answer {
  return _model->answer();
}
@end
