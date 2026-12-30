#!/bin/sh
# Builds the staged source tree in local/ inside the viva-linux container (see Dockerfile).
# Run stage.py and codegen.sh first. Usage: linux-app/build.sh [jobs]
# The ReXGlue SDK comes from local/sdk-linux, or from the folder VIVA_SDK.
set -eu
project=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$project/local/ccache"
exec docker run --rm --name viva-build --user "$(id -u):$(id -g)" --memory 10g --cpus 6 \
  -v "${VIVA_SDK:-$project/local/sdk-linux}:/work/sdk-linux:ro" -v "$project/local:/work" -w /work -e HOME=/tmp -e CCACHE_DIR=/work/ccache \
  viva-linux nice -n 15 sh -ec '
    cmake -S . -B build-linux -G Ninja -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_CXX_COMPILER_LAUNCHER=ccache -DCMAKE_EXE_LINKER_FLAGS=-fuse-ld=lld \
      -DREXGLUE_RECOMP_OPTIMIZATION=O1 -Drexglue_DIR=/work/sdk-linux/linux-amd64/lib/cmake/rexglue
    cmake --build build-linux --parallel '"${1:-8}"
