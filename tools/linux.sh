#!/bin/sh
# Jamra for Linux: the program, and its packages in build/linux-ARCH/out (an AppImage, .deb, .rpm,
# a .tar.gz with install.sh, a PKGBUILD). Needs Nim and retrokit (retroui's tool) on the PATH.
#   sh tools/linux.sh            for this machine alone, by its own compiler: no AppImage
#   sh tools/linux.sh x86_64     to give away: any x86-64 processor, glibc 2.31 and later
#   sh tools/linux.sh arm64      the same for arm64
# The two to give away are built by zig 0.15 from retroui's sources (RETRO_ZIG, RETROUI as in
# windows.sh), never by the machine's compiler: a new Linux's builds for new processors and for its
# own glibc, and the program does not start anywhere older (issue 1: "CPU ISA level is lower than
# required", from GitHub's Ubuntu 26.04). RETRO_GLIBC names another glibc.
set -e
here="$(cd "$(dirname "$0")/.." && pwd)"
cd "$here"
v="$(sh tools/version.sh)"
kit="${RETROUI:-$here/../retroui}"
glibc="${RETRO_GLIBC:-2.31}"

# (what a program to give away may ask of a computer; $1 the program)
fits_old_computers() {
  if readelf -n "$1" | grep -E 'ISA needed:.*x86-64-v[2-9]'; then
    echo "linux.sh: $1 asks for a newer processor than any x86-64"; return 1
  fi
  newest="$(readelf -V "$1" | grep -oE 'GLIBC_[0-9]+\.[0-9]+' | cut -d_ -f2 | sort -t. -k1,1n -k2,2n | tail -1)"
  if [ "$(printf '%s\n%s\n' "$newest" "$glibc" | sort -t. -k1,1n -k2,2n | tail -1)" != "$glibc" ]; then
    echo "linux.sh: $1 asks for glibc $newest, newer than $glibc"; return 1
  fi
  echo "$1: any processor of its kind, glibc $newest and later"
}

case "${1:-native}" in
  native)
    out=build/linux
    mkdir -p "$out"
    nim c -d:release --hints:off -o:"$out/jamra" src/jamra.nim
    arch="" ;;
  x86_64|amd64|arm64|aarch64)
    case "$1" in x86_64|amd64) arch=x86_64; cpu=amd64 ;; *) arch=aarch64; cpu=arm64 ;; esac
    [ -f "$kit/tools/zigcc.sh" ] || { echo "linux.sh: retroui's sources not found at $kit (set RETROUI)"; exit 1; }
    out="build/linux-$arch"
    mkdir -p "$out"
    RETRO_ZIG_TARGET="$arch-linux-gnu.$glibc" nim c -d:release --hints:off --os:linux --cpu:$cpu \
      --cc:clang --clang.exe:"$kit/tools/zigcc.sh" --clang.linkerexe:"$kit/tools/zigcc.sh" \
      --passL:-s --nimcache:"$out/cache" -o:"$out/jamra" src/jamra.nim
    fits_old_computers "$out/jamra" ;;
  *) echo "linux.sh: native, x86_64 or arm64"; exit 1 ;;
esac
rm -rf "$out/out"
retrokit linux "$out/jamra" --name:"Jamra" --version:"$v" --icon:assets/icon.png ${arch:+--arch:$arch} \
  --summary:"A Hacker News reader" --maintainer:"Sultan Al Isaiee <sultan@foxoman.net>" --license:MIT \
  -o:"$out/out"
if [ -n "$arch" ]; then
  image="$out/out/Jamra-$v-$arch.AppImage"
  nim c --hints:off --warnings:off -o:build/appimage "$kit/tools/appimage.nim"
  build/appimage "$out/jamra" Jamra "$v" assets/icon.png "$image" "Network;News;"
  # (with no network the kit's tool leaves a folder packed in its place: that is no AppImage)
  [ -f "$image" ] || { echo "linux.sh: no AppImage was made"; exit 1; }
fi
ls -l "$out/out"
