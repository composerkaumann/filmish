#!/bin/bash
set -euo pipefail
worker="$(cd "$(dirname "$0")/../.." && pwd)/filmish.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
for color in red blue; do
    ffmpeg -v error -f lavfi -i "color=$color:s=1920x1080" -frames:v 1 "$color.png"
done
ffmpeg -v error -f lavfi -i sine=duration=0.5:sample_rate=48000 -ac 2 -c:a pcm_s24le audio.wav
args=(--input "$work" --profile err --fps 25 --duration 1)
bash "$worker" "${args[@]}" --output silent.mov >/dev/null
[[ -z $(ffprobe -v error -select_streams a -show_entries stream=index -of csv=p=0 silent.mov) ]]
bash "$worker" "${args[@]}" --transition fade --transition-time 0.2 --audio audio.wav --output sound.mov >/dev/null
for file in silent.mov sound.mov; do
    fields=$(ffprobe -v error -select_streams v -show_entries frame=interlaced_frame,top_field_first -of csv=p=0 "$file")
    [[ $(grep -c '^1,1$' <<< "$fields") == 25 ]]
done
audio=$(ffprobe -v error -select_streams a -show_entries stream=codec_name,sample_rate,channels,duration_ts -of csv=p=0 sound.mov)
[[ $audio == pcm_s24le,48000,2,48000 ]]
ffmpeg -v error -f lavfi -i color=green:s=3840x2160 -frames:v 1 oversized.png
if bash "$worker" "${args[@]}" --image oversized.png --output rejected.mov >/dev/null 2>&1; then exit 1; fi
[[ ! -e rejected.mov ]]
