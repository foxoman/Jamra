#!/bin/sh
# apk.sh: Jamra for Android (arm64), with retroui's retroapk -- clang and lld, or zig; no NDK.
# A release built for speed: -O3, optimized as one program (full LTO), Nim's --opt:speed.
# Runtime checks stay on (the app reads what the network sends); add --nim:-d:danger to drop them.
# The APK is signed with retroapk's key (~/.retro/android): keep that folder, an update must be
# signed with the same key to install over the one before.
here="$(cd "$(dirname "$0")/.." && pwd)"
cd "$here" && retroapk src/jamra.nim --name:Jamra --id:net.foxoman.jamra --version:0.7.1 --code:10 \
  --icon:assets/icon.png --icon-fg:assets/icon-fg.png --icon-bg:#1E1D1C \
  --permission:INTERNET --share-target:text/plain \
  --links:https://news.ycombinator.com/item,https://news.ycombinator.com/user \
  --nim:-d:lto --nim:--opt:speed --nim:--passC:-O3 --nim:--stackTrace:off --nim:--lineTrace:off "$@" \
  && mv src/jamra.apk jamra.apk && echo "jamra.apk"
