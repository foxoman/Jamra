#!/bin/sh
# Jamra for Windows 10 and 11, built from Linux or macOS with zig 0.15's clang, as retroui builds
# its own: build/win-ARCH/Jamra.exe, with its icon and version.
#   sh tools/windows.sh            x86_64
#   sh tools/windows.sh arm64      Windows on Arm
# Needs Nim, zig 0.15 (pip install ziglang==0.15.2, or RETRO_ZIG its path) and retroui's
# sources (RETROUI their folder; ../retroui else).
set -e
here="$(cd "$(dirname "$0")/.." && pwd)"
cd "$here"
kit="${RETROUI:-$here/../retroui}"
[ -f "$kit/tools/zigcc.sh" ] || { echo "windows.sh: retroui's sources not found at $kit (set RETROUI)"; exit 1; }
v="$(sh tools/version.sh)"
case "${1:-x86_64}" in
  x86_64) arch=x86_64; target=x86_64-windows-gnu; cpu=amd64 ;;
  arm64|aarch64) arch=arm64; target=aarch64-windows-gnu; cpu=arm64 ;;
  *) echo "windows.sh: x86_64 or arm64"; exit 1 ;;
esac
if [ -z "${RETRO_ZIG:-}" ]; then
  RETRO_ZIG="$(python3 -c 'import ziglang, os; print(os.path.join(os.path.dirname(ziglang.__file__), "zig"))' 2>/dev/null || command -v zig || true)"
fi
case "$("$RETRO_ZIG" version 2>/dev/null)" in
  0.15.*) ;;
  *) echo "windows.sh: zig 0.15 is needed (pip install ziglang==0.15.2, or RETRO_ZIG its path)"; exit 1 ;;
esac
export RETRO_ZIG RETRO_ZIG_TARGET="$target"
out="build/win-$arch"
mkdir -p "$out"
nim c -r -d:release --hints:off --path:"$kit/src" --nimcache:"$out/cache-icon" -o:"$out/winicon" \
  "$kit/tools/winicon.nim" assets/icon.png "Jamra" "$v" "$out/Jamra.rc"
nim c -d:release -d:lto_incremental --nimcache:"$out/cache" --os:windows --cpu:"$cpu" --cc:clang \
  --clang.exe:"$kit/tools/zigcc.sh" --clang.linkerexe:"$kit/tools/zigcc.sh" --app:gui \
  --passL:-Wl,--subsystem,windows --passL:-lws2_32 --hints:off --passL:"$out/Jamra.rc" \
  -o:"$out/Jamra.exe" src/jamra.nim
ls -l "$out/Jamra.exe"
