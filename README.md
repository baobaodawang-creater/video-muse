# Video Muse - OpenClaw AI Video Skill

> A practical OpenClaw video-generation skill package for Chinese prompts, with moderation-safe prompt rewriting and script-based generation for Jimeng/Seedance workflows.

## What This Project Is

`video-muse` is a repository version of my local OpenClaw VideoMuse runtime setup.  
It focuses on:

- Chinese-to-English video prompt transformation
- Risk-aware rewriting for stricter platform moderation
- Script-driven generation flow for Seedance/Frameloop style pipelines
- OpenClaw agent prompt and model configuration backup

## Core Capabilities

- **VideoMuse role prompt**: clear behavior contract for the video agent (`SOUL.md`)
- **Generation scripts**:
  - `seedance-generate.sh` for Jimeng/Seedance style video generation
  - `frameloop-generate.sh` for Frameloop API flow
  - `video-lastframe.sh` for extracting the last frame (segment continuity)
  - `video-concat.sh` for concatenating multi-segment outputs
- **Model config export**: sanitized `models.json` for the video agent
- **Workspace docs**: OpenClaw workspace-level docs needed for context and behavior

## Included Files

```text
video-muse/
├── README.md
├── .gitignore
├── workspace-video/
│   ├── AGENTS.md
│   ├── BOOTSTRAP.md
│   ├── HEARTBEAT.md
│   ├── IDENTITY.md
│   ├── SOUL.md
│   ├── TOOLS.md
│   └── USER.md
├── agents/
│   └── video/
│       └── agent/
│           └── models.json
└── tools/
    ├── seedance-generate.sh
    ├── frameloop-generate.sh
    ├── video-lastframe.sh
    └── video-concat.sh
```

## Security Notes

- This repo intentionally excludes runtime-sensitive files:
  - `auth-profiles.json`
  - `sessions/`
  - `*.jsonl`
  - `workspace-state.json`
  - obvious token/api key secret files
- Exported `models.json` is sanitized (secret fields redacted).
- Scripts are adjusted to read credentials from env vars instead of hardcoded keys:
  - `JIMENG_SESSIONID`
  - `FRAMELOOP_API_KEY`

## Usage Hints

- Put these files into your OpenClaw runtime layout as needed.
- Ensure required env vars are set before running scripts:

```bash
export JIMENG_SESSIONID="..."
export FRAMELOOP_API_KEY="..."
```

## Sync Policy

This repo is intended as a clean, shareable source-of-truth subset of local runtime files.  
When local prompts/scripts evolve, sync updates here after redacting secrets.
