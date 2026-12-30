// Reaches functions of the Metal graphics driver. The runtime loads that library by itself when
// gpu.driver is "metal"; this header only finds it once it is there and never loads it.
#pragma once

#import <Foundation/Foundation.h>

#include <dlfcn.h>

#include <atomic>
#include <string>

namespace metal_driver {

// The driver's file in the app bundle.
inline NSString* Path() {
  NSURL* frameworks = NSBundle.mainBundle.privateFrameworksURL;
  return [frameworks URLByAppendingPathComponent:@"librexgpu-xenos-metal.dylib"].path;
}

namespace detail {

// The loaded driver, or null while the runtime has not loaded it (or runs on Vulkan).
inline void* Library() {
  static std::atomic<void*> found{nullptr};
  void* library = found.load(std::memory_order_relaxed);
  if (library == nullptr) {
    static const std::string path = Path().fileSystemRepresentation;
    // RTLD_NOLOAD: a handle only if the library is already in the process.
    library = dlopen(path.c_str(), RTLD_NOLOAD | RTLD_LAZY);
    found.store(library, std::memory_order_relaxed);
  }
  return library;
}

}  // namespace detail

// The driver's exported function `name` as a pointer of type Pointer. Null while the driver is not
// loaded and when it has no such function. Cheap; may be asked many times a second.
template <typename Pointer>
Pointer Function(const char* name) {
  void* library = detail::Library();
  return library ? reinterpret_cast<Pointer>(dlsym(library, name)) : nullptr;
}

}  // namespace metal_driver
