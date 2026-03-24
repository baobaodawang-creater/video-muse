#!/usr/bin/env bash
set -euo pipefail

FFMPEG_BIN="/opt/homebrew/bin/ffmpeg"
FFPROBE_BIN="/opt/homebrew/bin/ffprobe"
OUTPUT_DIR="$HOME/.openclaw/workspace/ai-outputs/videos"

info() { echo "INFO: $*" >&2; }
err() { echo "ERROR: $*" >&2; }

resolve_video() {
  local p="$1"
  if [[ -f "$p" ]]; then
    printf '%s\n' "$p"
    return 0
  fi
  if [[ "$p" != /* ]] && [[ -f "$OUTPUT_DIR/$p" ]]; then
    printf '%s\n' "$OUTPUT_DIR/$p"
    return 0
  fi
  return 1
}

if [[ $# -lt 1 || $# -gt 2 ]]; then
  err "Usage: bash video-lastframe.sh <video_file> [output_image]"
  exit 1
fi

if [[ ! -x "$FFMPEG_BIN" || ! -x "$FFPROBE_BIN" ]]; then
  err "FFmpeg/FFprobe not found at /opt/homebrew/bin/"
  exit 1
fi

mkdir -p "$OUTPUT_DIR"

if ! in_file=$(resolve_video "$1"); then
  err "Input video not found: $1"
  exit 1
fi

if [[ $# -eq 2 ]]; then
  if [[ "$2" = /* ]]; then
    out_image="$2"
  else
    out_image="$OUTPUT_DIR/$2"
  fi
else
  base_name=$(basename "$in_file")
  stem="${base_name%.*}"
  out_image="$OUTPUT_DIR/${stem}_lastframe.png"
fi

duration=$("$FFPROBE_BIN" -v error -show_entries format=duration -of default=nk=1:nw=1 "$in_file" 2>/dev/null || true)
if [[ -z "$duration" ]]; then
  err "Could not read video duration"
  exit 1
fi

ts=$(awk -v d="$duration" 'BEGIN { t=d-0.1; if (t<0) t=0; printf "%.3f", t }')
info "Extracting frame at ${ts}s from $in_file"

"$FFMPEG_BIN" -y -hide_banner -loglevel error -ss "$ts" -i "$in_file" -frames:v 1 "$out_image"

info "Last frame saved"
printf '%s\n' "$out_image"
