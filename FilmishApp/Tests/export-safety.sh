#!/bin/bash
set -euo pipefail
worker="$(cd "$(dirname "$0")/../.." && pwd)/filmish.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export REAL_PROBE="$(command -v ffprobe)"
ffmpeg -v error -f lavfi -i color=red:s=64x64 -frames:v 1 "$work/input.png"
output="$work/old video.mp4"
args=(--input "$work" --output "$output" --overwrite)
bash "$worker" "${args[@]}" --duration 1
cp "$output" "$work/original"
# Fail only the post-encode frame check, after FFmpeg produced a new movie.
cat > "$work/ffprobe" <<'PROBE'
#!/bin/bash
for arg in "$@"; do
    if [[ $arg == -count_frames ]]; then
        echo 0
        exit 0
    fi
done
exec "$REAL_PROBE" "$@"
PROBE
chmod +x "$work/ffprobe"
if PATH="$work:$PATH" bash "$worker" "${args[@]}" --duration 2 2>"$work/error"; then
    exit 1
fi
grep -q 'contains 0 frames' "$work/error"
cmp "$output" "$work/original"
bash "$worker" "${args[@]}" --duration 2
[[ $(ffprobe -v error -show_entries stream=nb_frames -of csv=p=0 "$output") == 60 ]]
! compgen -G "$work/.filmish.*" >/dev/null || exit 1
