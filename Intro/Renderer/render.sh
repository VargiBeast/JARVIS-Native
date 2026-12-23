#!/bin/bash
set -eo pipefail
cd "$(dirname "$0")"
w=${1:-3840}; h=${2:-2160}; fps=${3:-120}
if (( w < 400 || h < 400 || w%2 || h%2 || fps < 1 || 120%fps )); then echo "Use even dimensions >=400 and a rate dividing 120"; exit 1; fi
python3 prepare.py "$w" "$h"
g++ -std=c++17 -Ofast -march=native fly.cpp -o fly
./fly "$w" "$h" 0 $((120/fps)) | ffmpeg -v error -y -f rawvideo -pixel_format rgb24 -video_size "${w}x${h}" -framerate "$fps" -i - -i music.mp3 -map 0:v -map 1:a -map_metadata -1 -c:v libx264 -preset ultrafast -threads 3 -crf 17 -maxrate 180M -bufsize 180M -pix_fmt yuv420p -c:a aac -b:a 256k -movflags +faststart "../Aurora-${w}x${h}-${fps}.mp4"
