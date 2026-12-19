#!/bin/sh
# Jamra for Linux: the program, and its packages in build/linux/out (.deb, .rpm, a .tar.gz with
# install.sh, a PKGBUILD). Needs Nim and retrokit (retroui's tool) on the PATH.
set -e
here="$(cd "$(dirname "$0")/.." && pwd)"
cd "$here"
v="$(sh tools/version.sh)"
mkdir -p build/linux
nim c -d:release --hints:off -o:build/linux/jamra src/jamra.nim
retrokit linux build/linux/jamra --name:"Jamra" --version:"$v" --icon:assets/icon.png \
  --summary:"A Hacker News reader" --maintainer:"Sultan Al Isaiee <sultan@foxoman.net>" --license:MIT \
  -o:build/linux/out
ls -l build/linux/out
