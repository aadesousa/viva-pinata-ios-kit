#!/bin/bash
# Builds out/VivaPinata-unsigned.ipa on a Mac. Safe to run again: finished parts are kept.
#
#   ./build_ipa.sh [IMAGE.iso]
#
# IMAGE.iso is the image of your own disc. It is needed only while local/generated does not exist
# yet (the game's program translated to C++); see the README for making that on Linux instead.
#
# Two downloads are used and neither is part of this kit. Both are checked against their sha256:
#   - the ReXGlue 0.13.1 SDK for the Mac, from ReXGlue's own release;
#   - the iOS runtime package by ibuhs, from the public repository ibuhs/ac3ios. Parts of it were
#     published without a licence: read "The iOS runtime" in the README before you run this. To
#     use a copy you already have, put it at local/toolchain.tar.gz or set VIVA_RUNTIME.
#
# Settings, all optional:
#   VIVA_RUNTIME=path     the iOS runtime package (default local/toolchain.tar.gz,
#                         downloaded when it is not there)
#   VIVA_BUNDLE_ID=id     bundle identifier (default io.github.aadesousa.vivapinata)
#   VIVA_JOBS=n           compiler jobs (default 4)
#   VIVA_IOS_MIN=version  lowest iOS version (default 26.0, the only one tried)
set -euo pipefail

SDK_URL=https://github.com/rexglue/rexglue-sdk/releases/download/v0.13.1/rexglue-sdk-0.13.1-mac-arm64.zip
SDK_SHA256=95f16657b5299140a8aabea1524bca9f0f6a8df6d97a002842225e958ac03578
RUNTIME_URL=https://raw.githubusercontent.com/ibuhs/ac3ios/eca23a965b16f45653880ccbc67d4ef51798c2e0/toolchain.tar.gz
RUNTIME_SHA256=aa88899b26a2ab7b4d0903eca7628345b1282acc7dabdb5f81fb36a45a2f8713

cd "$(dirname "$0")"
kit=$PWD
image=${1:-}
runtime=${VIVA_RUNTIME:-$kit/local/toolchain.tar.gz}
jobs=${VIVA_JOBS:-4}

stop() {
  echo "build_ipa: $*" >&2
  exit 1
}

for tool in xcodebuild cmake ninja python3 curl unzip tar shasum; do
  command -v "$tool" >/dev/null || stop "'$tool' is missing. Install Xcode, and cmake and ninja (brew install cmake ninja)."
done
xcode=$(xcodebuild -version 2>&1) || stop "Xcode does not answer. Open it once, or run: sudo xcode-select -s /Applications/Xcode.app"
echo "${xcode%%$'\n'*}"

mkdir -p local

# 1. The ReXGlue SDK for the Mac (headers, CMake helpers, the code generator).
if [ ! -f local/sdk/mac-arm64/include/rex/ppc/context.h ]; then
  echo "== Fetching the ReXGlue 0.13.1 SDK"
  curl -fL --retry 3 -o local/rexglue-sdk.zip.part "$SDK_URL"
  echo "$SDK_SHA256  local/rexglue-sdk.zip.part" | shasum -a 256 -c - || stop "the SDK download is not the expected file"
  rm -rf local/sdk.part local/sdk
  unzip -q local/rexglue-sdk.zip.part -d local/sdk.part
  mv local/sdk.part local/sdk
  rm local/rexglue-sdk.zip.part
fi

# 2. The iOS runtime package, by ibuhs. Not part of this kit: see "The iOS runtime" in the README.
if [ ! -f local/runtime/licenses/LICENSE ]; then
  if [ ! -f "$runtime" ]; then
    [ -z "${VIVA_RUNTIME:-}" ] || stop "VIVA_RUNTIME names a file that is not there: $runtime"
    echo "== Fetching the iOS runtime package from its author's repository, github.com/ibuhs/ac3ios"
    echo "   (another author's work, partly without a licence; the README says what it is)"
    curl -fL --retry 3 -o "$runtime.part" "$RUNTIME_URL" ||
      stop "the iOS runtime package could not be fetched. If its author has moved or removed it, this kit cannot build without a copy of yours in $runtime"
    mv "$runtime.part" "$runtime"
  fi
  echo "$RUNTIME_SHA256  $runtime" | shasum -a 256 -c - || stop "$runtime is not the expected file"
  rm -rf local/runtime.part local/runtime
  mkdir local/runtime.part
  tar -xzf "$runtime" -C local/runtime.part
  mv local/runtime.part local/runtime
fi

# 3. The game's program as C++, made from your disc image. It stays in local/ on this computer.
if [ ! -f local/generated/default/sources.cmake ]; then
  [ -n "$image" ] || stop "there is no translated code in local/generated yet. Give your disc image: ./build_ipa.sh IMAGE.iso"
  [ "$(uname -m)" = arm64 ] || stop "the SDK's code generator runs on Apple Silicon only. Make local/generated on Linux (README, step 3 B) and copy it here."
  python3 stage.py "$image"
  echo "== Translating the game's program"
  (cd local && sdk/mac-arm64/bin/rexglue codegen viva_manifest.toml)
  [ -f local/generated/default/sources.cmake ] || stop "the code generator made no local/generated/default/sources.cmake"
elif [ -n "$image" ]; then
  python3 tools/check_disc.py "$image"
fi

# 4. The app.
python3 tools/check_ios_constants.py
launcher=()
if command -v ccache >/dev/null; then
  export CCACHE_SLOPPINESS=${CCACHE_SLOPPINESS:-pch_defines,time_macros,include_file_mtime,include_file_ctime}
  launcher=(-DCMAKE_CXX_COMPILER_LAUNCHER=ccache -DCMAKE_OBJCXX_COMPILER_LAUNCHER=ccache)
fi
echo "== Configuring"
cmake -S ios-app -B build -G Ninja -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphoneos \
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET="${VIVA_IOS_MIN:-26.0}" \
  -DCMAKE_BUILD_TYPE=Release -DREXGLUE_RECOMP_OPTIMIZATION=O1 ${launcher[@]+"${launcher[@]}"} \
  -DREXGLUE_SDK="$kit/local/sdk/mac-arm64" \
  -DREXGLUE_IOS_SOURCE="$kit/local/runtime/rexglue-source" \
  -DVIVA_METAL_DRIVER="$kit/local/runtime/xenios-gpu/ios/librexgpu-xenos-metal.dylib" \
  -DVIVA_RUNTIME_LICENSES="$kit/local/runtime/licenses" \
  -DVIVA_GENERATED_DIR="$kit/local/generated/default" \
  -DVIVA_BUNDLE_IDENTIFIER="${VIVA_BUNDLE_ID:-io.github.aadesousa.vivapinata}"
echo "== The port's own code (a minute or two)"
ninja -C build -j "$jobs" viva_app viva_remoteio
echo "== The translated game (the long part)"
ninja -C build -j "$jobs" viva_ios_cpu
echo "== The app"
ninja -C build -j "$jobs" viva
python3 tools/package_ipa.py build/viva.app out/VivaPinata-unsigned.ipa
shasum -a 256 out/VivaPinata-unsigned.ipa
echo "Done. The IPA contains the game's program and the runtime libraries: keep it to yourself."
