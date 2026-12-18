#!/bin/sh
# shot.sh NAME WxH "SCRIPT" [env...]: Jamra's picture on the recorded data, under Xvfb.
here="$(cd "$(dirname "$0")/.." && pwd)"
name="$1"; size="$2"; script="$3"; shift 3
db="${JAMRA_DATABASE:-/tmp/jamra-shot-$name.db}"
[ -n "$KEEPDB" ] || rm -f "$db" "$db-wal" "$db-shm"
env JAMRA_FIXTURES="$here/tests/fixtures" JAMRA_DATABASE="$db" RETRO_TEST=1 RETRO_SIZE="$size" \
    RETRO_SCRIPT="$script" RETRO_SNAPSHOT="$here/shots/$name.png" "$@" \
    xvfb-run -a -s "-screen 0 1700x1100x24" "$here/jamra"
echo "$name: exit $?"
