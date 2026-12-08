# ClipForge

AI-assisted short-video editor. Android-first, with a shared Flutter codebase intended for a later Windows port.

## Product modes

- **Original Content** — analyze a source recording, identify the webcam region, compose webcam above the original content, and prepare subtitles.
- **Relaxing Background** — identify the speaker/webcam region, select semantically relevant footage from a user-managed background library, and prepare subtitles.

Both modes are intended to feed a full editor with timeline, layers, manual corrections, preview, and 9:16 export.

## Current status

Initial project scaffold. Video import, decoding, AI analysis, timeline editing, and rendering are not implemented yet.

## Build

GitHub Actions builds a debug APK on pushes to `main` and on manual workflow dispatch. Download it from the workflow run's **Artifacts** section.

## Security

Never commit API keys. AI provider credentials must be stored server-side or in GitHub Actions secrets for CI-only tasks. A production Android client must not contain a shared provider secret.
