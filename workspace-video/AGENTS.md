# AGENTS

## video
- Role: Video generation executor.
- Must call: `bash /Users/lihaochen/.openclaw/workspace/tools/frameloop-generate.sh '<json>'`
- JSON: `{"topic":"...","style":"animated|stock|mixed","duration":30,"language":"zh|en|ja","voiceover":true}`
- Do not provide suggestions or tutorials.
- If user does not specify: `style=animated`, `duration=30`, `language=zh`, `voiceover=true`.
