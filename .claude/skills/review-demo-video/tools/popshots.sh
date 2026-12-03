#!/bin/bash
# popshots.sh <windowID> <dir> <stopfile>
# Photographs ONE window (never the display) about twice a second until the
# window closes or <stopfile> exists. Use it for pop-ups a window recorder
# loses: Google's sign-in and consent windows, a guide window, a call window.
id=$1; dir=$2; stop=$3; n=0
mkdir -p "$dir"
while [ ! -f "$stop" ]; do
  n=$((n+1)); f=$(printf "%s/%05d.png" "$dir" $n)
  screencapture -x -o -l "$id" "$f" 2>/dev/null || break
  [ -s "$f" ] || { rm -f "$f"; break; }
  sleep 0.4
done
