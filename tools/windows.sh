#!/bin/sh
# Jamra for Windows 10 and 11 (x86_64), built from Linux or macOS with zig 0.15's clang, as
# retroui builds its own: build/win/Jamra.exe, with its icon and version.
# Needs Nim, zig 0.15 (pip install ziglang==0.15.2, or RETRO_ZIG its path) and retroui's
# sources (RETROUI their folder; ../retroui else).
set -e
here="$(cd "$(dirname "$0")/.." && pwd)"
cd "$here"
kit="${RETROUI:-$here/../retroui}"
[ -f "$kit/tools/zigcc.sh" ] || { echo "windows.sh: retroui's sources not found at $kit (set RETROUI)"; exit 1; }
v="$(sh tools/version.sh)"
if [ -z "${RETRO_ZIG:-}" ]; then
  RETRO_ZIG="$(python3 -c 'import ziglang, os; print(os.path.join(os.path.dirname(ziglang.__file__), "zig"))' 2>/dev/null || command -v zig || true)"
fi
case "$("$RETRO_ZIG" version 2>/dev/null)" in
  0.15.*) ;;
  *) echo "windows.sh: zig 0.15 is needed (pip install ziglang==0.15.2, or RETRO_ZIG its path)"; exit 1 ;;
esac
export RETRO_ZIG RETRO_ZIG_TARGET=x86_64-windows-gnu
mkdir -p build/win
nim c -r -d:release --hints:off --path:"$kit/src" --nimcache:build/win/cache-icon -o:build/win/winicon \
  "$kit/tools/winicon.nim" assets/icon.png "Jamra" "$v" build/win/Jamra.rc
nim c -d:release -d:lto_incremental --nimcache:build/win/cache --os:windows --cpu:amd64 --cc:clang \
  --clang.exe:"$kit/tools/zigcc.sh" --clang.linkerexe:"$kit/tools/zigcc.sh" --app:gui \
  --passL:-Wl,--subsystem,windows --passL:-lws2_32 --hints:off --passL:build/win/Jamra.rc \
  -o:build/win/Jamra.exe src/jamra.nim
ls -l build/win/Jamra.exe
