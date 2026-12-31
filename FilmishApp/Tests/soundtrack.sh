#!/bin/bash
set -euo pipefail
worker="$(cd "$(dirname "$0")/../.." && pwd)/filmish.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
ffmpeg -v error -f lavfi -i color=red:s=64x64 -frames:v 1 still.png
ffmpeg -v error -f lavfi -i sine=duration=0.5:sample_rate=44100 -ac 2 short.wav
ffmpeg -v error -i short.wav -c:a aac short.m4a
ffmpeg -v error -i short.wav -ac 1 mono.wav
ffmpeg -v error -i short.wav -af apad=whole_dur=2 long.wav
for ext in mov mp4; do
    for file in short.wav short.m4a; do
        movie="$file.$ext"
        bash "$worker" --input "$work" --duration 1 --audio "$file" --output "$movie" >/dev/null
        duration=$(ffprobe -v error -select_streams a:0 -show_entries stream=duration -of csv=p=0 "$movie")
        if [[ $file == short.wav ]]; then
            [[ $duration == 1.000000 ]]
            ffmpeg -v error -i "$movie" -map 0:a -f s16le - | tail -c 88200 | cmp - <(dd if=/dev/zero bs=88200 count=1 2>/dev/null)
        else
            [[ $duration == 0.500000 ]]
        fi
    done
done
for file in mono.wav long.wav; do
    if bash "$worker" --input "$work" --duration 1 --audio "$file" --output rejected.mov >/dev/null 2>&1; then exit 1; fi
    [[ ! -e rejected.mov ]]
done
