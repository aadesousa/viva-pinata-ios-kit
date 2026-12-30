#!/bin/sh
# Translates the staged default.xex to C++ in local/generated (run stage.py first).
# The ReXGlue 0.13.1 linux-amd64 SDK is taken from local/sdk-linux, or from the folder VIVA_SDK
# (one that contains linux-amd64/).
set -eu
project=$(cd "$(dirname "$0")/.." && pwd)
sdk=${VIVA_SDK:-$project/local/sdk-linux}
exec docker run --rm --name viva-codegen --user "$(id -u):$(id -g)" --cpus 6 \
  -v "$sdk:/sdk:ro" -v "$project/local:/work" -w /work -e HOME=/tmp \
  viva-linux nice -n 10 /sdk/linux-amd64/bin/rexglue codegen viva_manifest.toml "$@"
