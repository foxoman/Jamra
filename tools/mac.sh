#!/bin/sh
# Jamra for macOS, on a Mac: Jamra.app and its .zip, for Apple silicon and Intel, signed ad hoc.
# Needs Nim and retrokit (retroui's tool) on the PATH.
set -e
here="$(cd "$(dirname "$0")/.." && pwd)"
cd "$here"
v="$(sh tools/version.sh)"
retrokit mac src/jamra.nim --universal --name:"Jamra" --id:net.foxoman.jamra --version:"$v" \
  --icon:assets/icon.png -o:build/mac "$@"
