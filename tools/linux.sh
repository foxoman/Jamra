#!/bin/sh
# Jamra's Linux packages, in build/linux-ARCH/out: .deb, .rpm, a .tar.gz with install.sh, a PKGBUILD.
# Needs Nim and retrokit (retroui's tool, 0.99.62 or newer) on the PATH.
#   sh tools/linux.sh            for this machine, by its own compiler
#   sh tools/linux.sh x86_64     to give away: any x86-64 processor, glibc 2.31 and later; an AppImage too
#   sh tools/linux.sh arm64      the same for arm64
# The two to give away are built by zig 0.15 (RETRO_ZIG, or pip install ziglang), never by the
# machine's compiler: a new Linux's builds for new processors and its own glibc, and the program does
# not start anywhere older (issue 1). RETRO_GLIBC names another glibc.
set -e
here="$(cd "$(dirname "$0")/.." && pwd)"
cd "$here"
v="$(sh tools/version.sh)"
case "${1:-native}" in
  native)
    out=build/linux
    mkdir -p "$out"
    nim c -d:release --hints:off -o:"$out/jamra" src/jamra.nim
    app="$out/jamra"; give="" ;;
  x86_64|amd64)  out=build/linux-x86_64;  app=src/jamra.nim; give="--arch:x86_64 --appimage" ;;
  arm64|aarch64) out=build/linux-aarch64; app=src/jamra.nim; give="--arch:aarch64 --appimage" ;;
  *) echo "linux.sh: native, x86_64 or arm64"; exit 1 ;;
esac
rm -rf "$out/out"
retrokit linux "$app" $give --name:"Jamra" --version:"$v" --icon:assets/icon.png \
  --summary:"A Hacker News reader" --maintainer:"Sultan Al Isaiee <sultan@foxoman.net>" --license:MIT \
  --categories:"Network;News;" -o:"$out/out"
# (the AppImage's name says its version, as the others' do)
for f in "$out"/out/Jamra-*.AppImage; do
  [ ! -f "$f" ] || mv "$f" "$out/out/Jamra-$v-${f##*/Jamra-}"
done
ls -l "$out/out"
