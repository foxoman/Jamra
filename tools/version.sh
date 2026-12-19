#!/bin/sh
# Jamra's version, as jamra.nimble has it.
here="$(cd "$(dirname "$0")/.." && pwd)"
sed -n 's/^version *= *"\(.*\)"/\1/p' "$here/jamra.nimble"
