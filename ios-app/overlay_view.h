// What the app draws over the running game: its settings, a note when no controller is connected,
// the progress of shader preparation and, when switched on, a performance display. The game is
// played with a controller only, so nothing here is a touch control for it.
#pragma once

#import <UIKit/UIKit.h>

namespace rex::gpu {
class IGraphicsSystem;
}

@interface OverlayView : UIView
- (instancetype)initWithGraphicsSystem:(rex::gpu::IGraphicsSystem&)graphics;
// Main thread, once for every frame of the app.
- (void)frame;
@end
