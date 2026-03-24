#!/usr/bin/env bash
set -euo pipefail

SESSION_ID="${JIMENG_SESSIONID:-}"
API_BASE_OVERRIDE="${JIMENG_API_BASE:-}"
POLL_MAX=120
POLL_INTERVAL=10
RETRY_MAX=3
RETRY_SLEEP=15

LAST_API_CODE=""
LAST_API_MESSAGE=""
LAST_FAILURE_TYPE=""

usage() {
  echo "Usage: $0 '{\"prompt\":\"视频描述\",\"duration\":5,\"ratio\":\"16:9\",\"resolution\":\"720p\",\"files\":[\"/path/a.jpg\"]}'" >&2
}

die() {
  echo "ERROR: $*" >&2
  exit 1
}

need_bin() {
  command -v "$1" >/dev/null 2>&1 || die "Missing required command: $1"
}

pick_out_dir() {
  if [[ -d "/Users/lihaochen/.openclaw/workspace/ai-outputs/videos" ]] || mkdir -p "/Users/lihaochen/.openclaw/workspace/ai-outputs/videos" 2>/dev/null; then
    echo "/Users/lihaochen/.openclaw/workspace/ai-outputs/videos"
    return
  fi
  local host_dir="${HOME}/openclaw/workspace/ai-outputs/videos"
  mkdir -p "$host_dir"
  echo "$host_dir"
}

api_bases() {
  if [[ -n "$API_BASE_OVERRIDE" ]]; then
    echo "$API_BASE_OVERRIDE"
    return
  fi
  if [[ -f "/.dockerenv" ]]; then
    printf '%s\n' "http://127.0.0.1:8000" "http://127.0.0.1:8000"
  else
    printf '%s\n' "http://127.0.0.1:8000" "http://127.0.0.1:8000"
  fi
}

http_json_post() {
  local base="$1"
  local path="$2"
  local payload="$3"
  curl -sS -m 600 -X POST "${base}${path}" \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer ${SESSION_ID}" \
    -d "$payload"
}

http_get() {
  local base="$1"
  local path="$2"
  curl -sS -m 120 -X GET "${base}${path}" \
    -H "Authorization: Bearer ${SESSION_ID}"
}

extract_generation_result() {
  local resp="$1"
  local direct_url task_id err_msg err_code

  LAST_API_CODE=""
  LAST_API_MESSAGE=""
  LAST_FAILURE_TYPE=""

  direct_url=$(echo "$resp" | jq -r '.data[0].url // .data.url // .url // empty' 2>/dev/null || true)
  if [[ -n "$direct_url" ]]; then
    echo "$direct_url"
    return 0
  fi

  err_code=$(echo "$resp" | jq -r '.errcode // .code // .error.code // empty' 2>/dev/null || true)
  err_msg=$(echo "$resp" | jq -r '.message // .error.message // empty' 2>/dev/null || true)
  LAST_API_CODE="$err_code"
  LAST_API_MESSAGE="$err_msg"

  if [[ -n "$err_msg" ]]; then
    LAST_FAILURE_TYPE="api"
    echo "API_CODE=${err_code:-unknown}" >&2
    echo "API_MESSAGE=${err_msg}" >&2
  fi

  task_id=$(echo "$resp" | jq -r '.data[0].id // .id // .task_id // .taskId // empty' 2>/dev/null || true)
  if [[ -z "$task_id" ]]; then
    return 10
  fi

  echo "INFO: got task_id=${task_id}, start polling" >&2
  for i in $(seq 1 "$POLL_MAX"); do
    local poll_resp poll_url poll_status
    poll_resp=$(http_get "$CURRENT_API_BASE" "/v1/video/generations/${task_id}" 2>/dev/null || true)
    if [[ -z "$poll_resp" || "$poll_resp" == "null" ]]; then
      poll_resp=$(http_get "$CURRENT_API_BASE" "/v1/videos/generations/${task_id}" 2>/dev/null || true)
    fi

    poll_url=$(echo "$poll_resp" | jq -r '.data[0].url // .data.url // .url // empty' 2>/dev/null || true)
    if [[ -n "$poll_url" ]]; then
      echo "$poll_url"
      return 0
    fi

    poll_status=$(echo "$poll_resp" | jq -r '.data[0].status // .data.status // .status // empty' 2>/dev/null || true)
    echo "[poll ${i}/${POLL_MAX}] task=${task_id} status=${poll_status:-unknown}" >&2
    sleep "$POLL_INTERVAL"
  done

  LAST_FAILURE_TYPE="api"
  LAST_API_MESSAGE="${LAST_API_MESSAGE:-poll timed out}"
  return 10
}

try_generate_text_video() {
  local base="$1"
  local model="$2"
  local prompt="$3"
  local ratio="$4"
  local duration="$5"
  local resolution="$6"

  local payload resp
  payload=$(jq -nc \
    --arg model "$model" \
    --arg prompt "$prompt" \
    --arg ratio "$ratio" \
    --arg resolution "$resolution" \
    --argjson duration "$duration" \
    '{model:$model,prompt:$prompt,ratio:$ratio,resolution:$resolution,duration:$duration}')

  resp=$(http_json_post "$base" "/v1/videos/generations" "$payload") || {
    LAST_FAILURE_TYPE="network"
    LAST_API_CODE=""
    LAST_API_MESSAGE="network request failed"
    return 2
  }
  extract_generation_result "$resp"
}

try_generate_seedance_with_files() {
  local base="$1"
  local model="$2"
  local prompt="$3"
  local ratio="$4"
  local duration="$5"
  shift 5
  local files=("$@")

  local args=(
    -sS -m 600 -X POST "${base}/v1/videos/generations"
    -H "Authorization: Bearer ${SESSION_ID}"
    -F "model=${model}"
    -F "prompt=${prompt}"
    -F "ratio=${ratio}"
    -F "duration=${duration}"
  )

  local f
  for f in "${files[@]}"; do
    args+=(-F "files=@${f}")
  done

  local resp
  resp=$(curl "${args[@]}") || {
    LAST_FAILURE_TYPE="network"
    LAST_API_CODE=""
    LAST_API_MESSAGE="network request failed"
    return 2
  }
  extract_generation_result "$resp"
}

should_retry_api_error() {
  # Retry only when upstream Jimeng responded with an API-level failure.
  [[ "${LAST_FAILURE_TYPE:-}" == "api" ]] || return 1
  [[ -n "${LAST_API_MESSAGE:-}" || -n "${LAST_API_CODE:-}" ]] || return 1
  return 0
}

run_with_api_retry() {
  local mode="$1"
  shift

  local i rc
  for i in $(seq 1 "$RETRY_MAX"); do
    case "$mode" in
      text)
        if url=$(try_generate_text_video "$@"); then
          echo "$url"
          return 0
        fi
        rc=$?
        ;;
      seedance)
        if url=$(try_generate_seedance_with_files "$@"); then
          echo "$url"
          return 0
        fi
        rc=$?
        ;;
      *)
        die "Unknown retry mode: $mode"
        ;;
    esac

    if should_retry_api_error && [[ "$i" -lt "$RETRY_MAX" ]]; then
      local wait_secs=$((RETRY_SLEEP * i))
      echo "WARN: Jimeng API error, retry ${i}/${RETRY_MAX} after ${wait_secs}s (code=${LAST_API_CODE:-n/a}, msg=${LAST_API_MESSAGE:-n/a})" >&2
      sleep "$wait_secs"
      continue
    fi

    return "$rc"
  done

  return 1
}

if [[ $# -ne 1 ]]; then
  usage
  exit 1
fi

[[ -n "$SESSION_ID" ]] || die "JIMENG_SESSIONID is required"

need_bin curl
need_bin jq

INPUT_JSON="$1"
echo "$INPUT_JSON" | jq empty >/dev/null 2>&1 || die "Input must be valid JSON"

prompt=$(echo "$INPUT_JSON" | jq -r '.prompt // .topic // .text // .messages[0].content // empty')
[[ -n "$prompt" ]] || die "prompt/topic is required"

duration=$(echo "$INPUT_JSON" | jq -r '.duration // 5')
if ! [[ "$duration" =~ ^[0-9]+$ ]]; then
  duration=5
fi
if [[ "$duration" -lt 4 ]]; then duration=4; fi
if [[ "$duration" -gt 15 ]]; then duration=15; fi

ratio=$(echo "$INPUT_JSON" | jq -r '.ratio // "16:9"')
resolution=$(echo "$INPUT_JSON" | jq -r '.resolution // "720p"')

# Resolve existing local files only; non-existing entries are ignored.
valid_files=()
while IFS= read -r p; do
  [[ -n "$p" ]] || continue
  if [[ -f "$p" ]]; then
    valid_files+=("$p")
  fi
done < <(echo "$INPUT_JSON" | jq -r '.files // [] | .[]' 2>/dev/null)

OUT_DIR=$(pick_out_dir)
video_url=""
used_model=""
used_base=""
CURRENT_API_BASE=""

while IFS= read -r base; do
  [[ -n "$base" ]] || continue
  CURRENT_API_BASE="$base"
  echo "INFO: trying API base ${base}" >&2

  if [[ "${#valid_files[@]}" -gt 0 ]]; then
    # File-conditioned path: use Seedance models only.
    if url=$(run_with_api_retry seedance "$base" "jimeng-video-seedance-2.0" "$prompt" "$ratio" "$duration" "${valid_files[@]}"); then
      video_url="$url"
      used_model="jimeng-video-seedance-2.0"
      used_base="$base"
      break
    fi
    if url=$(run_with_api_retry seedance "$base" "jimeng-video-seedance-2.0-fast" "$prompt" "$ratio" "$duration" "${valid_files[@]}"); then
      video_url="$url"
      used_model="jimeng-video-seedance-2.0-fast"
      used_base="$base"
      break
    fi
  else
    # Pure text path: try primary model first, then fallback models for transient upstream failures (e.g. -2007).
    for text_model in "jimeng-video-3.5-pro" "jimeng-video-3.0-pro" "jimeng-video-3.0"; do
      if url=$(run_with_api_retry text "$base" "$text_model" "$prompt" "$ratio" "$duration" "$resolution"); then
        video_url="$url"
        used_model="$text_model"
        used_base="$base"
        break 2
      fi
      echo "WARN: text model failed: ${text_model} (code=${LAST_API_CODE:-n/a}, msg=${LAST_API_MESSAGE:-n/a})" >&2
    done
  fi
done < <(api_bases)

[[ -n "$video_url" ]] || die "Failed to generate video URL from jimeng API"

filename="$(date +%Y%m%d_%H%M%S)_${used_model//[^a-zA-Z0-9._-]/_}.mp4"
out_file="${OUT_DIR}/${filename}"

curl -fL --retry 3 --retry-delay 2 "$video_url" -o "$out_file" >/dev/null

echo "SUCCESS"
echo "VIDEO_MODEL=${used_model}"
echo "VIDEO_API_BASE=${used_base}"
echo "VIDEO_URL=${video_url}"
echo "VIDEO_FILE=${out_file}"
echo "FILE=${out_file}"
