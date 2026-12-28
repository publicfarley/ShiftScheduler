#!/bin/bash
# Renders and encodes the film: ./build.sh [work dir]. Set SKIP_FRAMES=1 to reuse rendered frames.
# Asks where to save the videos; press Return for ~/Downloads.
set -euo pipefail
read -r -p "Save the videos to [$HOME/Downloads]: " OUT || true
OUT=${OUT:-$HOME/Downloads}; OUT=${OUT/#\~/$HOME}
mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
WORK=${1:-$(mktemp -d)}; mkdir -p "$WORK"; WORK=$(cd "$WORK" && pwd)
cd "$(dirname "$0")"; O="$OUT/shift-scheduler-ai-assistant-launch"
[ -n "${SKIP_FRAMES:-}" ] || node render.mjs "$WORK/full" 2 6 all
node audio.mjs "$WORK/a.wav"
CS="in_color_matrix=bt601:in_range=full:out_color_matrix=bt709:out_range=tv"
enc(){ ffmpeg -v error -y -framerate 30 -i "$WORK/full/%04d.jpg" -i "$WORK/a.wav" -vf "scale=$1:flags=lanczos:$CS,format=yuv420p" -c:v libx264 -preset faster -crf "$2" -colorspace bt709 -color_primaries bt709 -color_trc bt709 -af volume=-1.4dB -c:a aac -b:a 192k -t 29.7 -movflags +faststart "$O-$3.mp4"; }
enc 3840:2160 28 4k & a=$!; enc 1920:1080 23 1080p & b=$!; wait $a; wait $b
echo "Saved $O-4k.mp4 and $O-1080p.mp4"
