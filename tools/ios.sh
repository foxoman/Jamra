#!/bin/sh
# Jamra for iOS, on a Mac with Xcode: build/ios/Jamra.app and Jamra.ipa (a device's; signed ad
# hoc -- to install it, sign it with your own Apple ID: Xcode, AltStore, Sideloadly), and
# build/ios-sim/Jamra.app for the Simulator. Needs Nim and retroios (retroui's tool) on the PATH.
#   sh tools/ios.sh [--sign:"Apple Development: ..." --profile:dev.mobileprovision]
set -e
here="$(cd "$(dirname "$0")/.." && pwd)"
cd "$here"
v="$(sh tools/version.sh)"
code="$(sh tools/version.sh code)"
retroios src/jamra.nim --name:"Jamra" --id:net.foxoman.jamra --version:"$v" --code:"$code" \
  --icon:assets/icon.png --links:jamra --ipa -o:build/ios/Jamra.app "$@"
retroios src/jamra.nim --name:"Jamra" --id:net.foxoman.jamra --version:"$v" --code:"$code" \
  --icon:assets/icon.png --links:jamra --simulator -o:build/ios-sim/Jamra.app
(cd build/ios-sim && rm -f Jamra-simulator.zip && zip -qry Jamra-simulator.zip Jamra.app)
ls -l build/ios/Jamra.ipa build/ios-sim/Jamra-simulator.zip
