# ClipForge architecture

## Platform strategy

Flutter is the shared application layer. Android is the first target; Windows is a planned second target. Platform-specific media integrations stay behind interfaces so the editing domain does not depend on widgets or native APIs.

## Main modules (planned)

- `app/`: navigation, theme, screens, application state.
- `media/`: import, probing, playback, thumbnails, proxy generation, and speech-audio extraction.
- `projects/`: persistent project metadata, source media copies, project creation and listing.
- `editor/`: project model, timeline, tracks, clips, transforms, undo/redo.
- `subtitles/`: provider-neutral transcript model, word timing, caption styling.
- `ai/`: provider-neutral analysis and transcription contracts plus provider adapters.
- `backgrounds/`: categorized local/user-managed background library and semantic tags.
- `rendering/`: export profiles, render graph, FFmpeg integration.
- `storage/`: project persistence and media references.

## Current personal gateway integration

The Android app has a settings screen for an OpenAI-compatible gateway:

- Default base URL: `https://xerosharc.site/v1`.
- Default model: `gpt-6-luna`.
- Model catalog check: authenticated `GET /models`.
- Model smoke test: authenticated `POST /chat/completions` using the selected model; the UI displays the returned text and reports provider errors.
- API key, base URL, and selected model are stored with Android secure storage, not in source control.

This direct-to-gateway configuration is intended only for personal testing. A public release must route requests through a backend that owns provider credentials; never ship a shared API key in an APK.

## AI processing pipeline

1. Probe the input and detect available audio/video streams.
2. Extract speech audio as mono 16 kHz PCM WAV; transcribe it with word-level timestamps through a provider adapter.
3. Analyze transcript segments for topic, pacing, and candidate highlight ranges.
4. Detect scene changes and likely webcam regions.
5. Produce an editable edit-decision list (EDL), not a destructive final video.
6. Let the user review and correct the timeline.
7. Render a 9:16 output (initial target 1080x1920, 30 fps).

## Two automatic modes

### Original Content

Preserve source footage, detect the webcam region where possible, and compose a vertical layout with webcam above source content. Add editable captions. If webcam pixels are baked into the same frame, the occluded gameplay area cannot always be reconstructed perfectly.

### Relaxing Background

Use the speaker/webcam crop above a semantically selected clip from the user's background library. Match clip segments to speech, loop or replace footage as needed, and avoid repeating the same background within one project where possible.

## Provider and secret boundaries

The app depends on provider-neutral interfaces. Provider API keys must not be embedded in the Android package or committed to Git. Production requests go through a backend that owns provider credentials. GitHub Actions repository secrets are for CI only.

## Current implementation boundary

The app supports persistent projects in both editing modes, selecting a video through the system file picker, copying that source into the app's private project directory, listing/opening saved projects, and previewing imported video with playback controls. The preview reads duration, frame dimensions, and aspect ratio from the media player. A separate metadata probe reads file size, frame rate, video codec and bitrate, audio codec, sample rate, and channel count when the source format exposes them. Speech-audio extraction is implemented with the shared FFmpegKit runtime. It writes `audio/speech.wav` and `audio/audio_metadata.json` inside each project. A provider-neutral transcript document and transcription interface are in place; a concrete speech-recognition provider, scene analysis, timeline editing, and export remain future implementation work. The planned YouTube discovery flow accepts a free-form search request written by the user; the AI will use that brief to search and rank candidate videos.


## Speech transcription

- Extracted project audio is WAV PCM 16 kHz mono at `audio/speech.wav`.
- `OpenAiCompatibleTranscriptionProvider` sends multipart requests to `{gatewayBaseUrl}/audio/transcriptions` using the API key stored in Android secure storage.
- The default speech model is `whisper-1`, configurable in AI settings. The gateway must explicitly support the OpenAI-compatible audio transcription endpoint and `verbose_json` segment timestamps. A working `/chat/completions` endpoint does not prove audio support.
- Long WAV files are split into temporary 10-minute chunks to keep each upload below a conservative 24 MiB request limit. Returned segment timestamps are offset back into the original video timeline. Temporary chunks are deleted after transcription.
- Completed results are stored as `transcript.json` in the project directory and loaded again when the project is reopened.
- If the gateway rejects the route, model, or response format, the app surfaces the provider error; it never fabricates transcript data.


## Webcam detection and vertical composition

The first on-device composition pass samples frames from the first 90 seconds of a horizontal source video, runs Google ML Kit face detection, and clusters repeated face positions to infer a stable webcam crop. FFmpeg renders the crop into the upper 720 px of a 1080x1920 frame and the gameplay into the lower 1200 px. The detected overlay region is passed through FFmpeg's delogo filter on the gameplay branch to reduce duplicate webcam content. The rendered file is stored at \`output/vertical_webcam.mp4\` inside the project.

This first pass extracts a rectangular webcam panel, not a transparent person cutout. It cannot reconstruct gameplay pixels hidden behind a baked-in webcam overlay. Detection can fail when the webcam is absent from the sampled opening, very small, heavily animated, or obstructed. A later editor pass should expose manual crop correction and optional person segmentation.
