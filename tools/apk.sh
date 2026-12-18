#!/bin/sh
# apk.sh: Jamra for Android (arm64), with retroui's retroapk -- clang and lld, or zig; no NDK.
# The APK is signed with retroapk's key (~/.retro/android): keep that folder, an update must be
# signed with the same key to install over the one before.
here="$(cd "$(dirname "$0")/.." && pwd)"
cd "$here" && retroapk src/jamra.nim --name:Jamra --id:net.foxoman.jamra --version:0.2.0 --code:2 \
  --icon:assets/icon.png --icon-fg:assets/icon-fg.png --icon-bg:#1E1D1C \
  --permission:INTERNET --share-target:text/plain \
  --links:https://news.ycombinator.com/item,https://news.ycombinator.com/user "$@" \
  && mv src/jamra.apk jamra.apk && echo "jamra.apk"
