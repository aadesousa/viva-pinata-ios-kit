# Builds and runs the Linux test host. The ReXGlue SDK package was built with clang 20 against
# libstdc++ 13, which is what Ubuntu 24.04 has.
FROM ubuntu:24.04
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      clang-20 lld-20 llvm-20 g++-13 ninja-build cmake ccache python3 gdb \
      mesa-vulkan-drivers vulkan-tools libvulkan1 \
      xvfb xauth x11-utils xdotool imagemagick ffmpeg \
      libx11-6 libxext6 libxcursor1 libxi6 libxrandr2 libxss1 libxfixes3 libxtst6 libxkbcommon0 \
      libx11-xcb1 libasound2t64 libpulse0 pulseaudio pulseaudio-utils procps ca-certificates \
  && rm -rf /var/lib/apt/lists/*
ENV CC=clang-20 CXX=clang++-20
