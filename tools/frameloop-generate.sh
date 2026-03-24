#!/usr/bin/env bash
set -euo pipefail

API_BASE="https://frameloop.ai/api/v1"
API_KEY="${FRAMELOOP_API_KEY:-}"
OUT_DIR="/Users/lihaochen/.openclaw/workspace/ai-outputs/videos"
POLL_MAX=120
POLL_INTERVAL=10

usage() {
  echo "Usage: $0 '{\"topic\":\"主题\",\"style\":\"animated|stock|mixed\",\"duration\":30,\"language\":\"zh|en|ja\",\"voiceover\":true}'" >&2
}

die() {
  echo "ERROR: $*" >&2
  exit 1
}

api_call() {
  local method="$1"
  local path="$2"
  local body="${3:-}"
  local resp
  local curl_output

  if [[ -n "$body" ]]; then
    curl_output=$(curl -sS -m 60 -X "$method" \
      -H "Authorization: Bearer ${API_KEY}" \
      -H "Content-Type: application/json" \
      "${API_BASE}${path}" \
      -d "$body" \
      -w '\n%{http_code}' 2>&1)
  else
    curl_output=$(curl -sS -m 60 -X "$method" \
      -H "Authorization: Bearer ${API_KEY}" \
      "${API_BASE}${path}" \
      -w '\n%{http_code}' 2>&1)
  fi

  local curl_exit=$?
  echo "DEBUG: curl exit code: $curl_exit" >&2
  echo "DEBUG: curl output first 200 chars: '${curl_output:0:200}'" >&2

  local code
  code=$(echo "$curl_output" | tail -n1)
  local body_text
  body_text=$(echo "$curl_output" | sed '$d')
  echo "DEBUG: code extracted: $code" >&2
  echo "DEBUG: body_text length: ${#body_text}" >&2
  echo "$code"
  echo "$body_text"
}

mk_key() {
  local prefix="$1"
  printf '%s-%s-%s-%s' "$prefix" "$(date +%s)" "$RANDOM" "$$"
}

[[ -n "$API_KEY" ]] || die "FRAMELOOP_API_KEY is required"

if [[ $# -ne 1 ]]; then
  usage
  exit 1
fi

INPUT_JSON="$1"
python3 -c "import json, sys; json.loads(sys.argv[1])" "$INPUT_JSON" >/dev/null 2>&1 || die "Input must be valid JSON"

topic=$(python3 -c "import json, sys; d=json.loads(sys.argv[1]); print(d.get('topic', ''))" "$INPUT_JSON")
[[ -n "$topic" ]] || die "topic is required"

style=$(python3 -c "import json, sys; d=json.loads(sys.argv[1]); print(d.get('style', 'animated').lower())" "$INPUT_JSON")
case "$style" in
  animated|stock|mixed) ;;
  *) style="animated" ;;
esac

duration=$(python3 -c "import json, sys; d=json.loads(sys.argv[1]); print(int(d.get('duration', 30)))" "$INPUT_JSON")
if [[ "$duration" -lt 1 ]]; then
  duration=30
fi

language=$(python3 -c "import json, sys; d=json.loads(sys.argv[1]); print(d.get('language', 'zh').lower())" "$INPUT_JSON")
case "$language" in
  zh|en|ja) ;;
  zh-cn|zh_hans|cn) language="zh" ;;
  *) language="zh" ;;
esac

voiceover=$(python3 -c "import json, sys; d=json.loads(sys.argv[1]); print('false' if d.get('voiceover') == False else 'true')" "$INPUT_JSON")

video_type="ai_animated_video"
case "$style" in
  animated) video_type="ai_animated_video" ;;
  stock) video_type="stock_video" ;;
  mixed) video_type="ai_image_video" ;;
esac

# Fetch options for compatible defaults (voices/story types/visual style)
api_output=$(api_call GET "/options")
echo "DEBUG: api_output first 200 chars: '${api_output:0:200}'" >&2
options_code=$(echo "$api_output" | head -n1)
options_body=$(echo "$api_output" | tail -n+2)
echo "DEBUG: options_code: $options_code" >&2
echo "DEBUG: options_body first 100 chars: '${options_body:0:100}'" >&2
[[ "$options_code" == "200" ]] || die "Failed to fetch /options (HTTP ${options_code}): ${options_body}"

voice_provider="standard"
if [[ "$duration" -gt 120 ]]; then
  # API requires premium voice for idea duration > 120
  voice_provider="premium"
fi

# Debug: print options_body length
echo "DEBUG: options_body length: ${#options_body}" >&2

voice_id=$(python3 -c "
import json, sys
try:
    d = json.loads(sys.argv[1])
    vp = sys.argv[2]
    voice_options = d.get('data', {}).get('voiceOptions', {})
    print('DEBUG: voice_options keys:', list(voice_options.keys()), file=sys.stderr)
    voice_list = voice_options.get(vp, [])
    print('DEBUG: voice_list length for', vp, ':', len(voice_list), file=sys.stderr)
    if voice_list:
        voice_id = voice_list[0].get('id', '')
        print(voice_id)
    else:
        print('')
except Exception as e:
    print('ERROR:', e, file=sys.stderr)
    print('')
" "$options_body" "$voice_provider")
echo "DEBUG: voice_id after first attempt: '$voice_id'" >&2

if [[ -z "$voice_id" ]]; then
  voice_provider="standard"
  voice_id=$(python3 -c "
import json, sys
try:
    d = json.loads(sys.argv[1])
    voice_options = d.get('data', {}).get('voiceOptions', {})
    voice_list = voice_options.get('standard', [])
    if voice_list:
        voice_id = voice_list[0].get('id', '')
        print(voice_id)
    else:
        print('')
except Exception as e:
    print('ERROR:', e, file=sys.stderr)
    print('')
" "$options_body")
  echo "DEBUG: voice_id after fallback: '$voice_id'" >&2
fi
[[ -n "$voice_id" ]] || die "No usable voiceId found in /options"

story_type=$(python3 -c "import json, sys; d=json.loads(sys.argv[1]); print(d.get('storyType', ''))" "$INPUT_JSON")
if [[ -z "$story_type" ]]; then
  story_type=$(python3 -c "import json, sys; d=json.loads(sys.argv[1]); print(d.get('data', {}).get('requestFields', {}).get('storyType', ['general'])[0])" "$options_body")
fi

visual_style=$(python3 -c "import json, sys; d=json.loads(sys.argv[1]); print(d.get('visualStyle', ''))" "$INPUT_JSON")
if [[ -z "$visual_style" ]]; then
  visual_style=$(python3 -c "import json, sys; d=json.loads(sys.argv[1]); print(d.get('data', {}).get('visualStyles', [{}])[0].get('id', ''))" "$options_body")
fi

# Keep voice fields valid even if caller sets voiceover=false (schema requires voice fields)
if [[ "$voiceover" == "false" ]]; then
  :
fi

project_payload=$(python3 -c "
import json, sys, uuid, time, random, os
title = sys.argv[1]
content = sys.argv[2]
language = sys.argv[3]
story_type = sys.argv[4]
voice_provider = sys.argv[5]
voice_id = sys.argv[6]
video_type = sys.argv[7]
visual_style = sys.argv[8]
duration = int(sys.argv[9])
idempotency_key = f'project-{int(time.time())}-{random.randint(0, 9999)}-{os.getpid()}'

payload = {
    'title': title,
    'inputType': 'idea',
    'content': content,
    'duration': duration,
    'language': language,
    'storyType': story_type,
    'voiceProvider': voice_provider,
    'voiceId': voice_id,
    'musicId': 'no_music',
    'aspectRatio': '9:16',
    'videoType': video_type,
    'idempotencyKey': idempotency_key
}

if video_type in ['ai_image_video', 'ai_animated_video']:
    payload['imageModel'] = 'standard'

if video_type == 'ai_animated_video':
    payload['animationModel'] = 'standard'

if video_type != 'stock_video' and visual_style:
    payload['visualStyle'] = visual_style

print(json.dumps(payload))
" "$topic" "$topic" "$language" "$story_type" "$voice_provider" "$voice_id" "$video_type" "$visual_style" "$duration")

read -r project_code project_body < <(api_call POST "/project" "$project_payload")
if [[ "$project_code" != "200" && "$project_code" != "201" ]]; then
  die "Project creation failed (HTTP ${project_code}): ${project_body}"
fi

project_id=$(python3 -c "import json, sys; d=json.loads(sys.argv[1]); print(d.get('data', {}).get('projectId', ''))" "$project_body")
[[ -n "$project_id" ]] || die "Project created but missing projectId: ${project_body}"

render_payload=$(python3 -c "
import json, sys, uuid, time, random, os
idempotency_key = f'render-{int(time.time())}-{random.randint(0, 9999)}-{os.getpid()}'
print(json.dumps({'idempotencyKey': idempotency_key}))
")
read -r render_code render_body < <(api_call POST "/project/${project_id}/render" "$render_payload")
if [[ "$render_code" != "200" && "$render_code" != "201" ]]; then
  die "Render start failed (HTTP ${render_code}): ${render_body}"
fi

mkdir -p "$OUT_DIR"

for ((i=1; i<=POLL_MAX; i++)); do
  read -r status_code status_body < <(api_call GET "/project/${project_id}/render")
  if [[ "$status_code" != "200" ]]; then
    echo "[poll ${i}/${POLL_MAX}] HTTP ${status_code} -> ${status_body}" >&2
    sleep "$POLL_INTERVAL"
    continue
  fi

  render_status=$(python3 -c "import json, sys; d=json.loads(sys.argv[1]); print(d.get('data', {}).get('status', ''))" "$status_body")
  progress=$(python3 -c "import json, sys; d=json.loads(sys.argv[1]); print(d.get('data', {}).get('progress', 0))" "$status_body")
  output_url=$(python3 -c "import json, sys; d=json.loads(sys.argv[1]); print(d.get('data', {}).get('outputUrl', ''))" "$status_body")

  echo "[poll ${i}/${POLL_MAX}] project=${project_id} status=${render_status} progress=${progress}"

  case "$render_status" in
    completed)
      [[ -n "$output_url" ]] || die "Render completed but outputUrl missing"
      out_file="${OUT_DIR}/$(date +%Y%m%d_%H%M%S)_${project_id}.mp4"
      curl -fL --retry 3 --retry-delay 2 "$output_url" -o "$out_file"
      echo "VIDEO_PROJECT_ID=${project_id}"
      echo "VIDEO_STATUS=${render_status}"
      echo "VIDEO_URL=${output_url}"
      echo "VIDEO_FILE=${out_file}"
      exit 0
      ;;
    failed|cancelled)
      die "Render ended with status=${render_status}; body=${status_body}"
      ;;
    not_started|queued|processing|"")
      ;;
    *)
      echo "[poll ${i}/${POLL_MAX}] Unknown status=${render_status}" >&2
      ;;
  esac

  sleep "$POLL_INTERVAL"
done

die "Render polling timed out after $((POLL_MAX * POLL_INTERVAL)) seconds"
