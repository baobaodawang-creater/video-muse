#!/usr/bin/env bash
set -euo pipefail

FFMPEG_BIN="/opt/homebrew/bin/ffmpeg"
FFPROBE_BIN="/opt/homebrew/bin/ffprobe"
OUTPUT_DIR="$HOME/.openclaw/workspace/ai-outputs/videos"
TMP_DIR=""

info() { echo "INFO: $*" >&2; }
warn() { echo "WARN: $*" >&2; }
err() { echo "ERROR: $*" >&2; }

cleanup() {
  if [[ -n "$TMP_DIR" && -d "$TMP_DIR" ]]; then
    rm -rf "$TMP_DIR"
  fi
}
trap cleanup EXIT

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

mk_concat_list() {
  local list_file="$1"
  shift
  : > "$list_file"
  local f esc
  for f in "$@"; do
    esc=${f//\'/\'\\\'\'}
    printf "file '%s'\n" "$esc" >> "$list_file"
  done
}

normalize_clip() {
  local in_file="$1"
  local out_file="$2"
  local width="$3"
  local height="$4"
  "$FFMPEG_BIN" -y -hide_banner -loglevel error -i "$in_file" \
    -vf "fps=24,scale=${width}:${height}:force_original_aspect_ratio=decrease,pad=${width}:${height}:(ow-iw)/2:(oh-ih)/2" \
    -c:v libx264 -preset veryfast -crf 23 -pix_fmt yuv420p \
    -c:a aac -b:a 128k -ar 48000 -ac 2 \
    "$out_file"
}

if [[ $# -lt 3 ]]; then
  err "Usage: bash video-concat.sh <output_filename> <video1> <video2> [video3] ..."
  exit 1
fi

if [[ ! -x "$FFMPEG_BIN" || ! -x "$FFPROBE_BIN" ]]; then
  err "FFmpeg/FFprobe not found at /opt/homebrew/bin/"
  exit 1
fi

mkdir -p "$OUTPUT_DIR"

out_arg="$1"
shift

if [[ "$out_arg" = /* ]]; then
  out_file="$out_arg"
else
  out_file="$OUTPUT_DIR/$out_arg"
fi

declare -a inputs=()
for raw in "$@"; do
  if ! resolved=$(resolve_video "$raw"); then
    err "Input video not found: $raw"
    exit 1
  fi
  inputs+=("$resolved")
done

if [[ "${#inputs[@]}" -lt 2 ]]; then
  err "At least 2 input videos are required"
  exit 1
fi

TMP_DIR=$(mktemp -d)
quick_list="$TMP_DIR/concat_quick.txt"
mk_concat_list "$quick_list" "${inputs[@]}"

info "Trying fast concat demuxer (copy mode)..."
if "$FFMPEG_BIN" -y -hide_banner -loglevel error -f concat -safe 0 -i "$quick_list" -c copy "$out_file"; then
  info "Fast concat succeeded"
  printf '%s\n' "$out_file"
  exit 0
fi

warn "Fast concat failed, falling back to re-encode mode"

base_res=$("$FFPROBE_BIN" -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0:s=x "${inputs[0]}" 2>/dev/null || true)
if [[ "$base_res" =~ ^[0-9]+x[0-9]+$ ]]; then
  base_w="${base_res%x*}"
  base_h="${base_res#*x}"
else
  base_w=1280
  base_h=720
fi
info "Using base resolution: ${base_w}x${base_h}"

declare -a normalized=()
idx=0
for in_file in "${inputs[@]}"; do
  idx=$((idx + 1))
  nfile="$TMP_DIR/norm_${idx}.mp4"
  info "Normalizing clip $idx: $in_file"
  normalize_clip "$in_file" "$nfile" "$base_w" "$base_h"
  normalized+=("$nfile")
done

norm_list="$TMP_DIR/concat_norm.txt"
mk_concat_list "$norm_list" "${normalized[@]}"

info "Concatenating normalized clips..."
"$FFMPEG_BIN" -y -hide_banner -loglevel error -f concat -safe 0 -i "$norm_list" -c copy "$out_file"

info "Concat completed"
printf '%s\n' "$out_file"
