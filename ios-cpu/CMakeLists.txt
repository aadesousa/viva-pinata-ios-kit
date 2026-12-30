# The translated game code as the object library viva_ios_cpu, for an iPhone. Used by
# ../ios-app, and it also configures on its own to compile only this part.
cmake_minimum_required(VERSION 3.25)

# A device build cannot link and run CMake's test programs; a static library is enough for them.
set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)
project(viva_ios_cpu LANGUAGES CXX)

set(REXGLUE_SDK "" CACHE PATH "The unpacked ReXGlue 0.13.1 SDK for the Mac (folder mac-arm64)")
set(VIVA_GENERATED_DIR "${CMAKE_CURRENT_LIST_DIR}/../local/generated/default"
    CACHE PATH "Output of the code generator for default.xex"
)

string(TOLOWER "${CMAKE_OSX_SYSROOT}" viva_sysroot)
if (NOT CMAKE_SYSTEM_NAME STREQUAL "iOS" OR NOT viva_sysroot MATCHES "iphoneos"
    OR NOT CMAKE_OSX_ARCHITECTURES STREQUAL "arm64"
)
  message(FATAL_ERROR "This builds for an iPhone only. Configure with -DCMAKE_SYSTEM_NAME=iOS "
                      "-DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_OSX_ARCHITECTURES=arm64."
  )
endif ()
if (NOT EXISTS "${REXGLUE_SDK}/include/rex/ppc/context.h")
  message(FATAL_ERROR "REXGLUE_SDK is not a ReXGlue SDK: '${REXGLUE_SDK}'")
endif ()
if (NOT EXISTS "${VIVA_GENERATED_DIR}/sources.cmake")
  message(FATAL_ERROR "No generated code in '${VIVA_GENERATED_DIR}'. Run the code generator "
                      "first (stage.py, then rexglue codegen in local/)."
  )
endif ()

include("${VIVA_GENERATED_DIR}/sources.cmake")
if (NOT GENERATED_PREFIX STREQUAL "viva" OR NOT GENERATED_SOURCES)
  message(FATAL_ERROR "'${VIVA_GENERATED_DIR}' does not hold the code of project viva")
endif ()

# viva_register.cpp is left out. It is one function with a call for each of about 20,000
# translated functions, which takes a compiler many minutes, and nothing calls it: the runtime
# fills its function table from the list in viva_init.cpp (kPPCFuncMappings). The file would only
# matter if the game imported functions from other translated modules, and this game has none.
list(FILTER GENERATED_SOURCES EXCLUDE REGEX "/viva_register\\.cpp$")

# The SDK's own choice of options for generated code. It reads REXGLUE_RECOMP_OPTIMIZATION.
include("${REXGLUE_SDK}/lib/cmake/rexglue/rexglue_recomp_options.cmake")
rexglue_recomp_options(viva_recomp_options viva_recomp_optimized)

add_library(viva_ios_cpu OBJECT ${GENERATED_SOURCES})
set_target_properties(
  viva_ios_cpu PROPERTIES CXX_STANDARD 23 CXX_STANDARD_REQUIRED ON CXX_EXTENSIONS OFF
)
target_include_directories(viva_ios_cpu PRIVATE "${REXGLUE_SDK}/include" "${VIVA_GENERATED_DIR}")
# The runtime libraries for iOS were built with this, and the headers must agree with them.
target_compile_definitions(viva_ios_cpu PRIVATE REX_PHYSICAL_OFFSET_IN_CODE=1)
target_compile_options(
  viva_ios_cpu
  PRIVATE ${viva_recomp_options}
          -fexperimental-library
          -fno-char8_t
          # The generated code reads guest memory through casts.
          -fno-strict-aliasing
          # Without time stamps the precompiled header is the same file after every rebuild, so a
          # compile cache can reuse what was compiled with it.
          -Xclang
          -fno-pch-timestamp
)
target_precompile_headers(viva_ios_cpu PRIVATE "${VIVA_GENERATED_DIR}/viva_pch.h")
