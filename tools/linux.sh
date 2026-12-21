#!/bin/sh
# Jamra for Linux: the program, and its packages in build/linux-ARCH/out (.deb, .rpm, a .tar.gz
# with install.sh, a PKGBUILD). Needs Nim and retrokit (retroui's tool) on the PATH.
#   sh tools/linux.sh            this machine's processor
#   sh tools/linux.sh arm64      for arm64 from another machine (zig 0.15 and retroui's sources:
#                                RETRO_ZIG, RETROUI as in windows.sh), against glibc 2.31
set -e
here="$(cd "$(dirname "$0")/.." && pwd)"
cd "$here"
v="$(sh tools/version.sh)"
arch="${1:-native}"
case "$arch" in
  native)
    out=build/linux
    mkdir -p "$out"
    nim c -d:release --hints:off -o:"$out/jamra" src/jamra.nim
    archFlag="" ;;
  arm64|aarch64)
    kit="${RETROUI:-$here/../retroui}"
    [ -f "$kit/tools/zigcc.sh" ] || { echo "linux.sh: retroui's sources not found at $kit (set RETROUI)"; exit 1; }
    out=build/linux-arm64
    mkdir -p "$out"
    RETRO_ZIG_TARGET="aarch64-linux-gnu.${RETRO_GLIBC:-2.31}" nim c -d:release --hints:off --os:linux --cpu:arm64 \
      --cc:clang --clang.exe:"$kit/tools/zigcc.sh" --clang.linkerexe:"$kit/tools/zigcc.sh" \
      --passL:-s --nimcache:"$out/cache" -o:"$out/jamra" src/jamra.nim
    archFlag="--arch:aarch64" ;;
  *) echo "linux.sh: native or arm64"; exit 1 ;;
esac
retrokit linux "$out/jamra" --name:"Jamra" --version:"$v" --icon:assets/icon.png $archFlag \
  --summary:"A Hacker News reader" --maintainer:"Sultan Al Isaiee <sultan@foxoman.net>" --license:MIT \
  -o:"$out/out"
ls -l "$out/out"
