#!/bin/sh
# Jamra's version, as jamra.nimble has it; `version.sh code` its number for the stores
# (1.2.3 is 10203: each release's is larger than the one before).
here="$(cd "$(dirname "$0")/.." && pwd)"
v="$(sed -n 's/^version *= *"\(.*\)"/\1/p' "$here/jamra.nimble")"
if [ "${1:-}" = code ]; then
  echo "$v" | awk -F. '{ print $1 * 10000 + $2 * 100 + $3 }'
else
  echo "$v"
fi
