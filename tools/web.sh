#!/bin/sh
# Jamra as a web page, in build/web (index.html and what is beside it: put the folder on any
# web server). Needs clang, wasm-ld and retroweb (retroui's tool) on the PATH.
#   sh tools/web.sh [--lto:thin] [--out:DIR]
set -e
here="$(cd "$(dirname "$0")/.." && pwd)"
cd "$here"
retroweb src/jamra.nim --name:"Jamra" --icon:assets/icon.png --out:build/web "$@"
