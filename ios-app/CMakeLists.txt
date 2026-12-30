# Viva Pinata as an iPhone app bundle, build/viva.app.
#
#   cmake -S ios-app -B build -G Ninja -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphoneos \
#     -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0 -DCMAKE_BUILD_TYPE=Release \
#     -DREXGLUE_SDK=... -DREXGLUE_IOS_SOURCE=... -DVIVA_METAL_DRIVER=... -DVIVA_RUNTIME_LICENSES=...
#
# Targets: viva_app (the port's own code; quick, build it first), viva_remoteio (the audio
# driver), viva_ios_cpu (the translated game; long) and viva (the bundle).
cmake_minimum_required(VERSION 3.25)

set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)
project(viva LANGUAGES CXX OBJCXX)

set(REXGLUE_SDK "" CACHE PATH "The unpacked ReXGlue 0.13.1 SDK for the Mac (folder mac-arm64)")
set(REXGLUE_IOS_SOURCE "" CACHE PATH "rexglue-source of the iOS runtime package")
set(VIVA_METAL_DRIVER "" CACHE FILEPATH "librexgpu-xenos-metal.dylib of the iOS runtime package")
set(VIVA_RUNTIME_LICENSES "" CACHE PATH "licenses folder of the iOS runtime package")
# Saved games belong to the identifier: a build with another one starts without them.
set(VIVA_BUNDLE_IDENTIFIER "io.github.aadesousa.vivapinata"
    CACHE STRING "Bundle identifier of the app"
)

set(viva_runtime_libraries "${REXGLUE_IOS_SOURCE}/out/ios-arm64")
foreach (
  needed IN
  ITEMS "REXGLUE_SDK|${REXGLUE_SDK}/include/rex/ppc/context.h"
        "REXGLUE_IOS_SOURCE|${viva_runtime_libraries}/librexbase.dylib"
        "REXGLUE_IOS_SOURCE|${REXGLUE_IOS_SOURCE}/thirdparty/sdl3/include/SDL3/SDL_main.h"
        "VIVA_METAL_DRIVER|${VIVA_METAL_DRIVER}"
        "VIVA_RUNTIME_LICENSES|${VIVA_RUNTIME_LICENSES}/LICENSE"
)
  string(REPLACE "|" ";" needed "${needed}")
  list(GET needed 0 variable)
  list(GET needed 1 file)
  if (NOT EXISTS "${file}" OR IS_DIRECTORY "${file}")
    message(FATAL_ERROR "${variable} is not set or wrong: there is no file '${file}'")
  endif ()
endforeach ()

# The translated game: target viva_ios_cpu, and the variable VIVA_GENERATED_DIR.
add_subdirectory(../ios-cpu ios-cpu)

# Libraries of the runtime that the program uses symbols of ...
set(viva_linked rexbase rexppc rexapp rexkernel rexxam rexxbdm SDL3.0 rexgpu-xenos-vulkan)
# ... and those the runtime opens by name when it starts. All of them go into the bundle.
set(viva_opened_by_name rexfilesystem rexhid rexapu rexui rexgpu rexapu-sdl3 rexhid-sdl3
                         rexui-sdl3
)
set(viva_link_files "")
set(viva_bundled_libraries "${VIVA_METAL_DRIVER}")
foreach (name IN LISTS viva_linked viva_opened_by_name)
  set(file "${viva_runtime_libraries}/lib${name}.dylib")
  if (NOT EXISTS "${file}")
    message(FATAL_ERROR "The runtime package lacks ${file}")
  endif ()
  list(APPEND viva_bundled_libraries "${file}")
  if (name IN_LIST viva_linked)
    list(APPEND viva_link_files "${file}")
  endif ()
endforeach ()

# What ReXGlue's headers need from every file that includes them here. The runtime package's
# headers come before the SDK's: its native_window.h knows the UIKit window.
function (viva_uses_rexglue target)
  set_target_properties(
    ${target}
    PROPERTIES CXX_STANDARD 23
               CXX_STANDARD_REQUIRED ON
               CXX_EXTENSIONS OFF
               OBJCXX_STANDARD 23
               OBJCXX_STANDARD_REQUIRED ON
               OBJCXX_EXTENSIONS OFF
  )
  target_include_directories(
    ${target} SYSTEM PRIVATE "${REXGLUE_IOS_SOURCE}/include" "${REXGLUE_SDK}/include"
  )
  target_compile_definitions(${target} PRIVATE REX_PHYSICAL_OFFSET_IN_CODE=1)
  target_compile_options(
    ${target} PRIVATE -Wall -Wextra -fexperimental-library -fno-char8_t
                      $<$<COMPILE_LANGUAGE:OBJCXX>:-fobjc-arc>
  )
endfunction ()

# The port's own code, apart from the bundle so that it compiles (and fails) in a minute.
add_library(
  viva_app OBJECT
  main.mm
  start_screen.mm
  overlay_view.mm
  text_entry.cpp
  text_entry_view.mm
  menu_list.mm
  controllers.mm
  vibration.mm
  gpu_hold.mm
  disc_check.cpp
  ../game_fixes.cpp
)
viva_uses_rexglue(viva_app)
target_include_directories(
  viva_app PRIVATE "${VIVA_GENERATED_DIR}" "${CMAKE_CURRENT_SOURCE_DIR}/.."
                    "${REXGLUE_IOS_SOURCE}/thirdparty/sdl3/include"
)

# The audio driver, a library of its own that the runtime opens by name.
add_library(viva_remoteio SHARED remoteio.mm)
viva_uses_rexglue(viva_remoteio)
set_target_properties(
  viva_remoteio
  PROPERTIES OUTPUT_NAME rexapu-remoteio
             CXX_VISIBILITY_PRESET hidden
             OBJCXX_VISIBILITY_PRESET hidden
             BUILD_WITH_INSTALL_RPATH ON
             INSTALL_RPATH "@loader_path"
)
target_link_options(viva_remoteio PRIVATE -fexperimental-library)
target_link_libraries(
  viva_remoteio PRIVATE "${viva_runtime_libraries}/librexbase.dylib" objc
                         "-framework Foundation" "-framework AVFoundation" "-framework AudioToolbox"
)

# The bundle.
add_executable(viva MACOSX_BUNDLE $<TARGET_OBJECTS:viva_app> $<TARGET_OBJECTS:viva_ios_cpu>)
set_target_properties(
  viva
  PROPERTIES LINKER_LANGUAGE CXX
             MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/Info.plist.in"
             MACOSX_BUNDLE_GUI_IDENTIFIER "${VIVA_BUNDLE_IDENTIFIER}"
             BUILD_WITH_INSTALL_RPATH ON
             INSTALL_RPATH "@executable_path/Frameworks"
)
target_link_options(viva PRIVATE -fexperimental-library)
target_link_libraries(
  viva
  PRIVATE ${viva_link_files}
          objc
          "-framework Foundation"
          "-framework UIKit"
          "-framework CoreGraphics"
          "-framework QuartzCore"
          "-framework GameController"
          "-framework CoreHaptics"
)
add_dependencies(viva viva_remoteio)

# What the bundle holds besides the program. The steps run after every link; listing the inputs
# as link dependencies makes a change to any of them link, and so copy, again.
file(GLOB viva_icons CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/icons/*.png")
file(GLOB_RECURSE viva_license_files CONFIGURE_DEPENDS "${VIVA_RUNTIME_LICENSES}/*"
     "${CMAKE_CURRENT_SOURCE_DIR}/../third-party/*"
)
set_property(
  TARGET viva
  APPEND
  PROPERTY LINK_DEPENDS ${viva_bundled_libraries} $<TARGET_FILE:viva_remoteio> ${viva_icons}
           ${viva_license_files}
)
set_property(
  DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/Info.plist.in"
)
set(viva_bundle "$<TARGET_BUNDLE_CONTENT_DIR:viva>")
add_custom_command(
  TARGET viva
  POST_BUILD
  COMMAND ${CMAKE_COMMAND} -E rm -rf "${viva_bundle}/Frameworks" "${viva_bundle}/Licenses"
  COMMAND ${CMAKE_COMMAND} -E make_directory "${viva_bundle}/Frameworks"
  COMMAND ${CMAKE_COMMAND} -E copy ${viva_bundled_libraries} $<TARGET_FILE:viva_remoteio>
          "${viva_bundle}/Frameworks"
  COMMAND ${CMAKE_COMMAND} -E copy ${viva_icons} "${viva_bundle}"
  COMMAND ${CMAKE_COMMAND} -E copy_directory "${VIVA_RUNTIME_LICENSES}" "${viva_bundle}/Licenses"
  COMMAND ${CMAKE_COMMAND} -E copy_directory "${CMAKE_CURRENT_SOURCE_DIR}/../third-party"
          "${viva_bundle}/Licenses"
  COMMENT "Filling viva.app: libraries, icons, licences"
  VERBATIM
)
