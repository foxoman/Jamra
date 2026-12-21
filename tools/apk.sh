#!/bin/sh
# apk.sh: Jamra for Android (arm64), with retroui's retroapk -- clang and lld, or zig; no NDK.
# retroapk's own release build: -d:release, optimized as one program (thin LTO), stripped. The
# kit's apps are made and tried this way; flags of our own (full LTO, -O3) are left out since a
# crash in the web view that could not be traced. Runtime checks stay on.
# The APK is signed with retroapk's key (~/.retro/android): keep that folder, an update must be
# signed with the same key to install over the one before.
here="$(cd "$(dirname "$0")/.." && pwd)"
cd "$here" && retroapk src/jamra.nim --name:Jamra --id:net.foxoman.jamra \
  --version:"$(sh tools/version.sh)" --code:"$(sh tools/version.sh code)" \
  --icon:assets/icon.png --icon-fg:assets/icon-fg.png --icon-bg:#1E1D1C \
  --permission:INTERNET --share-target:text/plain --background --widget \
  --links:https://news.ycombinator.com/item,https://news.ycombinator.com/user "$@" \
  && { if [ -f src/jamra.apk ]; then mv src/jamra.apk jamra.apk && echo "jamra.apk"; fi; }
