#!/bin/bash
# tests/run.sh <ReXGlue SDK include folder>: builds and runs the controller test and the text entry
# test with clang++ (or $CXX).
set -e
here=$(cd "$(dirname "$0")" && pwd)
include=$1
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
${CXX:-clang++} -std=c++23 -O1 -g -fsanitize=${SANITIZE:-address,undefined} -Wall -fno-char8_t -pthread \
  -I"$include" "$here/pad_input_test.cpp" -o "$out/test"
"$out/test"
${CXX:-clang++} -std=c++23 -O1 -g -fsanitize=${SANITIZE:-address,undefined} -Wall -fno-char8_t -pthread \
  "$here/text_entry_test.cpp" "$here/../ios-app/text_entry.cpp" -o "$out/text"
"$out/text"
