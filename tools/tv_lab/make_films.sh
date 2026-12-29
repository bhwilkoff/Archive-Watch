#!/usr/bin/env bash
# The films: a moving test picture with its own clock in it, and a tone. make_films.sh DIR small|big|short ...
#   small  25 min, 360p, 0.8 Mbps: archive.org's own small copy
#   big    20 min, 720p, 10 Mbps, about 1.5 GB: more than the app may save
#   short  2 min: an episode
set -euo pipefail
dir=$1; shift; mkdir -p "$dir"
make() {   # name seconds size kbps
  local v=$(( $4 - 96 ))
  ffmpeg -v error -y -f lavfi -i "testsrc2=s=$3:r=24,noise=alls=${5}:allf=t" -f lavfi -i "sine=f=330:r=44100" -t "$2" \
    -c:v libx264 -preset ultrafast -profile:v main -pix_fmt yuv420p -g 96 \
    -b:v "${v}k" -minrate "${v}k" -maxrate "${v}k" -bufsize "${v}k" -x264-params nal-hrd=cbr \
    -c:a aac -b:a 96k -movflags +faststart "$dir/$1.mp4"
  ls -l "$dir/$1.mp4"
}
for f in "$@"; do case $f in
  small) make small 1500 640x360 800 0 ;;
  big)   make big 1200 1280x720 10000 12 ;;
  short) make short 120 640x360 800 0 ;;
esac; done
