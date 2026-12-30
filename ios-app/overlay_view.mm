#import "overlay_view.h"

#import <QuartzCore/QuartzCore.h>

#include <dlfcn.h>
#include <mach/mach.h>
#include <sys/resource.h>

#include <cstdint>
#include <cstdio>
#include <optional>

#include <rex/gpu/graphics_system.h>

#include "controllers.h"
#include "gpu_hold.h"
#import "menu_list.h"
#include "metal_driver.h"
#include "preferences.h"
#include "text_entry.h"
#import "text_entry_view.h"

namespace {

constexpr CFTimeInterval kLookEvery = 0.1;          // shader state and the performance switch
constexpr CFTimeInterval kFiguresEvery = 0.5;       // new numbers in the performance display
constexpr CFTimeInterval kShaderNoteLingers = 0.8;  // so the note does not flicker
constexpr CGFloat kSettingsWidth = 560;
constexpr CGFloat kSettingsMargin = 16;

using Counter = uint64_t (*)();
using PrebuildProgress = bool (*)(uint64_t* done, uint64_t* total);

// Seconds of processor time the process has used, on all cores together.
std::optional<double> ProcessorSeconds() {
  struct rusage usage;
  if (getrusage(RUSAGE_SELF, &usage) != 0) {
    return std::nullopt;
  }
  const auto seconds = [](const timeval& time) { return double(time.tv_sec) + time.tv_usec / 1e6; };
  return seconds(usage.ru_utime) + seconds(usage.ru_stime);
}

// Nanoseconds the GPU has worked for this app, from whichever driver runs.
std::optional<uint64_t> GpuBusyNanoseconds() {
  Counter counter = metal_driver::Function<Counter>("RexMetalGpuBusyNanoseconds");
  if (!counter) {
    static const Counter vulkan =
        reinterpret_cast<Counter>(dlsym(RTLD_DEFAULT, "ReXGpuBusyNanoseconds"));
    counter = vulkan;
  }
  if (!counter) {
    return std::nullopt;
  }
  return counter();
}

// The memory iOS charges the app with, and limits it by.
std::optional<double> FootprintGB() {
  task_vm_info_data_t info;
  mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
  if (task_info(mach_task_self(), TASK_VM_INFO, reinterpret_cast<task_info_t>(&info), &count) !=
      KERN_SUCCESS) {
    return std::nullopt;
  }
  return double(info.phys_footprint) / double(1u << 30);
}

NSString* HeatWord() {
  switch (NSProcessInfo.processInfo.thermalState) {
    case NSProcessInfoThermalStateNominal:
      return @"ok";
    case NSProcessInfoThermalStateFair:
      return @"warm";
    case NSProcessInfoThermalStateSerious:
      return @"hot";
    case NSProcessInfoThermalStateCritical:
      return @"too hot";
  }
  return @"-";
}

NSString* Percent(std::optional<double> share) {
  if (!share || *share < 0) {
    return @"-";
  }
  return [NSString stringWithFormat:@"%.0f%%", *share * 100];
}

UILabel* MakeLabel(CGFloat size, UIFontWeight weight) {
  UILabel* label = [[UILabel alloc] init];
  label.font = [UIFont monospacedDigitSystemFontOfSize:size weight:weight];
  label.textColor = UIColor.whiteColor;
  label.textAlignment = NSTextAlignmentCenter;
  label.numberOfLines = 0;
  label.translatesAutoresizingMaskIntoConstraints = NO;
  return label;
}

// A dark rounded box around a label, readable over any picture. Starts hidden, takes no touches.
UIView* MakePanel(UILabel* label, CGFloat padding) {
  UIView* panel = [[UIView alloc] init];
  panel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.72];
  panel.layer.cornerRadius = 10;
  panel.layer.borderWidth = 1;
  panel.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
  panel.userInteractionEnabled = NO;
  panel.hidden = YES;
  panel.translatesAutoresizingMaskIntoConstraints = NO;
  [panel addSubview:label];
  [NSLayoutConstraint activateConstraints:@[
    [label.topAnchor constraintEqualToAnchor:panel.topAnchor constant:padding],
    [label.bottomAnchor constraintEqualToAnchor:panel.bottomAnchor constant:-padding],
    [label.leadingAnchor constraintEqualToAnchor:panel.leadingAnchor constant:padding * 1.5],
    [label.trailingAnchor constraintEqualToAnchor:panel.trailingAnchor constant:-padding * 1.5],
  ]];
  return panel;
}

}  // namespace

@implementation OverlayView {
  rex::gpu::IGraphicsSystem* _graphics;

  UILabel* _figures;
  UIView* _figuresPanel;
  UILabel* _shaderNote;
  UIView* _shaderNotePanel;
  UIView* _controllerPanel;

  UIView* _cover;
  UIProgressView* _coverBar;
  UILabel* _coverCounts;

  UIView* _backdrop;  // not nil while the settings are open
  TextEntryView* _textEntry;  // not nil while the game waits for a name

  CFTimeInterval _nextLook;
  CFTimeInterval _nextFigures;
  CFTimeInterval _coverSince;
  CFTimeInterval _shaderNoteUntil;

  // What the performance display compares with.
  CFTimeInterval _measuredAt;
  std::optional<double> _processorBefore;
  std::optional<uint64_t> _gpuBefore;
}

- (instancetype)initWithGraphicsSystem:(rex::gpu::IGraphicsSystem&)graphics {
  if (!(self = [super initWithFrame:CGRectZero])) {
    return nil;
  }
  _graphics = &graphics;
  self.backgroundColor = UIColor.clearColor;
  self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  UILayoutGuide* safe = self.safeAreaLayoutGuide;

  [self buildCover];

  _figures = MakeLabel(12, UIFontWeightMedium);
  _figuresPanel = MakePanel(_figures, 5);
  [self addSubview:_figuresPanel];

  _shaderNote = MakeLabel(13, UIFontWeightMedium);
  _shaderNotePanel = MakePanel(_shaderNote, 6);
  [self addSubview:_shaderNotePanel];

  UILabel* controller = MakeLabel(20, UIFontWeightSemibold);
  controller.text = @"Connect a controller to go on";
  _controllerPanel = MakePanel(controller, 16);
  [self addSubview:_controllerPanel];

  [NSLayoutConstraint activateConstraints:@[
    [_figuresPanel.topAnchor constraintEqualToAnchor:safe.topAnchor constant:6],
    [_figuresPanel.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:6],
    [_shaderNotePanel.topAnchor constraintEqualToAnchor:safe.topAnchor constant:6],
    [_shaderNotePanel.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
    [_controllerPanel.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
    [_controllerPanel.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
  ]];

  UITapGestureRecognizer* twoTaps =
      [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(openSettings)];
  twoTaps.numberOfTapsRequired = 2;
  [self addGestureRecognizer:twoTaps];

  // The running game gets the stored choices.
  ApplySettings();
  return self;
}

// The black screen with a bar that hides the game while the driver rebuilds its saved shaders.
- (void)buildCover {
  _cover = [[UIView alloc] init];
  _cover.backgroundColor = UIColor.blackColor;
  _cover.userInteractionEnabled = NO;
  _cover.hidden = YES;
  _cover.translatesAutoresizingMaskIntoConstraints = NO;
  [self addSubview:_cover];

  UILabel* heading = MakeLabel(22, UIFontWeightSemibold);
  heading.text = @"Getting the graphics ready";
  _coverBar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
  _coverBar.trackTintColor = [UIColor colorWithWhite:1 alpha:0.2];
  _coverBar.progressTintColor = UIColor.whiteColor;
  _coverCounts = MakeLabel(15, UIFontWeightRegular);
  UILabel* comfort = MakeLabel(14, UIFontWeightRegular);
  comfort.textColor = [UIColor colorWithWhite:0.7 alpha:1];
  comfort.text = @"Only the first start takes this long. Later ones are quick.";

  UIStackView* column =
      [[UIStackView alloc] initWithArrangedSubviews:@[ heading, _coverBar, _coverCounts, comfort ]];
  column.axis = UILayoutConstraintAxisVertical;
  column.spacing = 14;
  column.translatesAutoresizingMaskIntoConstraints = NO;
  [_cover addSubview:column];

  UILayoutGuide* safe = self.safeAreaLayoutGuide;
  [NSLayoutConstraint activateConstraints:@[
    [_cover.topAnchor constraintEqualToAnchor:self.topAnchor],
    [_cover.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
    [_cover.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
    [_cover.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
    [column.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
    [column.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
    [column.widthAnchor constraintEqualToAnchor:safe.widthAnchor multiplier:0.6],
  ]];
}

#pragma mark - Settings

- (void)openSettings {
  if (_backdrop || _textEntry) {
    return;
  }
  gpu_hold::Set(gpu_hold::kSettings, true);
  controllers::SetGameInput(false);
  controllers::TakeMenuPresses();  // what was pressed in the game is not meant for the list

  _backdrop = [[UIView alloc] initWithFrame:self.bounds];
  _backdrop.backgroundColor = [UIColor colorWithWhite:0 alpha:0.6];
  _backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  [self addSubview:_backdrop];

  __weak OverlayView* weak = self;
  NSMutableArray<MenuRow*>* rows = [NSMutableArray array];
  [rows addObject:[MenuRow rowWithTitle:@"Back to the game" action:^{ [weak closeSettings]; }]];
  [rows addObjectsFromArray:SettingsRows()];
  MenuList* list = [[MenuList alloc] initWithRows:rows];
  list.tag = 1;
  list.translatesAutoresizingMaskIntoConstraints = NO;
  [_backdrop addSubview:list];

  UILayoutGuide* safe = _backdrop.safeAreaLayoutGuide;
  NSLayoutConstraint* preferred = [list.widthAnchor constraintEqualToConstant:kSettingsWidth];
  preferred.priority = UILayoutPriorityDefaultHigh;
  [NSLayoutConstraint activateConstraints:@[
    preferred,
    [list.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
    [list.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
    [list.leadingAnchor constraintGreaterThanOrEqualToAnchor:safe.leadingAnchor
                                                    constant:kSettingsMargin],
    [list.trailingAnchor constraintLessThanOrEqualToAnchor:safe.trailingAnchor
                                                  constant:-kSettingsMargin],
  ]];
}

- (void)closeSettings {
  if (!_backdrop) {
    return;
  }
  [_backdrop removeFromSuperview];
  _backdrop = nil;
  controllers::SetGameInput(true);
  gpu_hold::Set(gpu_hold::kSettings, false);
}

#pragma mark - Text entry

// The game opened the Xbox keyboard (to name a pinata or a garden) and its thread waits in
// text_entry::Ask. True while the keys are on the screen, and in the frame they come up.
- (bool)handleTextEntry:(uint32_t)presses {
  if (!_textEntry) {
    const std::optional<text_entry::Request> request = text_entry::Take();
    if (!request) {
      return false;
    }
    [self closeSettings];
    controllers::SetGameInput(false);
    controllers::TakeMenuPresses();  // pressed for the game, not for the keys
    controllers::TakeSettingsHold();
    _textEntry = [[TextEntryView alloc] initWithRequest:*request];
    _textEntry.frame = self.bounds;
    [self addSubview:_textEntry];
    return true;
  }
  controllers::TakeSettingsHold();  // a hold made now must not open the settings afterwards
  if (presses) {
    [_textEntry press:presses];
  }
  if ([_textEntry finished]) {
    text_entry::Finish([_textEntry answer]);
    [_textEntry removeFromSuperview];
    _textEntry = nil;
    controllers::SetGameInput(true);
  }
  return true;
}

#pragma mark - Every frame

- (void)frame {
  controllers::Refresh();
  const bool connected = controllers::IsConnected();
  gpu_hold::Set(gpu_hold::kNoController, !connected);
  gpu_hold::Refresh();
  _controllerPanel.hidden = connected || _backdrop || _textEntry;

  // Always taken, or presses would pile up for the next time a screen of the app opens.
  const uint32_t presses = controllers::TakeMenuPresses();
  if ([self handleTextEntry:presses]) {
    // The keys have the controller; the settings stay shut.
  } else if (!_backdrop) {
    if (controllers::TakeSettingsHold()) {
      [self openSettings];
    }
  } else if (presses & (controllers::kCancel | controllers::kStart)) {
    std::fprintf(stderr, "Settings: %s -> closed\n", controllers::PressNames(presses).c_str());
    [self closeSettings];
  } else if (presses) {
    [(MenuList*)[_backdrop viewWithTag:1] press:presses];
  }

  const CFTimeInterval now = CACurrentMediaTime();
  if (now < _nextLook) {
    return;
  }
  _nextLook = now + kLookEvery;
  const bool covered = [self showShaderPreparationAt:now];
  [self showShaderNoteAt:now unless:covered];
  [self showFiguresAt:now];
}

// True while the cover is up.
- (bool)showShaderPreparationAt:(CFTimeInterval)now {
  uint64_t done = 0;
  uint64_t total = 0;
  const auto progress = metal_driver::Function<PrebuildProgress>("RexMetalShaderPrebuildProgress");
  if (!progress || !progress(&done, &total)) {
    _cover.hidden = YES;
    return false;
  }
  if (_cover.hidden) {
    _cover.hidden = NO;
    _coverSince = now;
  }
  const int seconds = int(now - _coverSince);
  if (total == 0) {
    _coverBar.progress = 0;
    _coverCounts.text = [NSString stringWithFormat:@"Reading the saved shaders (%d s)", seconds];
  } else {
    _coverBar.progress = float(double(done < total ? done : total) / double(total));
    _coverCounts.text =
        [NSString stringWithFormat:@"%llu of %llu (%d s)", (unsigned long long)done,
                                   (unsigned long long)total, seconds];
  }
  return true;
}

- (void)showShaderNoteAt:(CFTimeInterval)now unless:(bool)covered {
  const auto backlog = metal_driver::Function<Counter>("RexMetalShaderBacklog");
  const uint64_t waiting = backlog ? backlog() : 0;
  if (waiting > 0) {
    _shaderNote.text =
        [NSString stringWithFormat:@"Shaders to build: %llu", (unsigned long long)waiting];
    _shaderNoteUntil = now + kShaderNoteLingers;
  }
  _shaderNotePanel.hidden = covered || now >= _shaderNoteUntil;
}

- (void)showFiguresAt:(CFTimeInterval)now {
  if (!preferences::Get(preferences::kPerformanceDisplay)) {
    _figuresPanel.hidden = YES;
    _measuredAt = 0;  // the next display starts with fresh readings
    return;
  }
  _figuresPanel.hidden = NO;
  if (now < _nextFigures) {
    return;
  }
  _nextFigures = now + kFiguresEvery;

  const std::optional<double> processor = ProcessorSeconds();
  const std::optional<uint64_t> gpu = GpuBusyNanoseconds();
  std::optional<double> processor_share;
  std::optional<double> gpu_share;
  const double passed = now - _measuredAt;
  if (_measuredAt > 0 && passed > 0) {
    if (processor && _processorBefore) {
      const double cores = double(NSProcessInfo.processInfo.activeProcessorCount);
      processor_share = (*processor - *_processorBefore) / passed / (cores > 0 ? cores : 1);
    }
    if (gpu && _gpuBefore && *gpu >= *_gpuBefore) {
      gpu_share = double(*gpu - *_gpuBefore) / 1e9 / passed;
    }
  }
  _measuredAt = now;
  _processorBefore = processor;
  _gpuBefore = gpu;

  const std::optional<double> memory = FootprintGB();
  NSString* memory_text = memory ? [NSString stringWithFormat:@"%.2f GB", *memory] : @"-";
  _figures.text =
      [NSString stringWithFormat:@"%.0f fps   cpu %@   gpu %@   mem %@   temp %@",
                                 _graphics->GetFrameStats().fps, Percent(processor_share),
                                 Percent(gpu_share), memory_text, HeatWord()];
}

@end
