# Pomegranate v1.1

Pomegranate is a SwiftUI macOS prototype for an "awkward motion AI" companion: a small character that feels hesitant, alive, and responsive to simple state, voice, camera, and pet-window interactions.

Pomegranate is an evolving research-oriented application rather than a polished commercial product. The project intentionally keeps the motion bridge readable: AI/core state flows through Cherry Connection before it reaches the renderers, and camera/microphone input stays inside trilobite Engine.

## v1.1

- Expands Arils with 2D Quality and experimental depth-assisted 2.5D rendering,
  original-resolution subject masks, safer head ownership and seam repair,
  face-tracking input, pose-sweep integrity checks, and reviewable face-layout
  alternatives. The 2.5D path adds restrained horizontal and vertical head
  motion; it is not a reconstructed 3D model.
- Adds the independent `Arils-ex` package for experimental three-view joint
  rigging, visibility/occlusion handling, manual joint correction, and 2-bone
  arm deformation.
- Adds a `Setting with AI` workflow and local LM Studio support alongside
  Ollama. AI face-marker suggestions remain previews until the user explicitly
  approves a build; Codex and Claude Code actions retain per-operation approval.
- Adds optional localhost LaMa underpainting and Pet Evasion betas. Both are off
  by default and retain non-ML or stationary fallbacks.
- Includes two independent experiments that are not yet connected to the main
  app: `ScreenshotAnswer`, a local screenshot/audio question helper for LM
  Studio, and `SubtitleGapFiller`, a no-server Chromium extension that previews
  missing subtitle words before filling them.
- The repository has now passed 50,000 lines (`tokei` counts more than 51,000 in
  this release tree). This is not a quality metric, but it did happen.

Imported illustrations vary considerably, so extreme poses can still expose a
seam or distorted detail. Rebuild an existing Arils avatar to apply the latest
rigging and underpaint improvements.

## What Works

- SwiftUI shape-only prototype character.
- Four prepared official image characters.
- Optional Pet Evasion beta that moves the floating pet away from an approaching pointer, then returns home (off by default).
- Idle, thinking, listening, and surprised motion states.
- Optional microphone listening reaction.
- Optional local camera face landmarks: face position drives gaze/close-face
  surprise, while roll/yaw/pitch and eye/mouth contour ratios add a blended
  performance bias to imported Arils pets. Vision runs at 7 Hz only after
  camera permission is granted; the debug panel reports its measured cost.
- Manual image rigging for imported illustrations.
- Save/load rig JSON and save a local floating pet.
- Local LM Studio or Ollama conversation.
- Local/on-device and external-agent routing with Codex App Server and Claude Code CLI support.
- Per-action approval cards for Codex and Claude Code commands, file changes, and extra permissions.
- Fixed personalities for official characters and an editable personality for imported characters.
- Optional local neural TTS server scripts.
- Optional LaMa underpaint beta for imported Arils characters (off by default).
- Optional `Setting with AI` wizard for Arils. AI marker changes stay as a preview until the user approves the build; manual alignment remains available.

## Included Experiments

- [`Arils`](Arils/README.md) — one- or two-image automatic rigging, motion, and
  Metal rendering used by Pomegranate.
- [`Arils-ex`](Arils-ex/README.md) — an independent three-view articulated 2D
  character research package.
- [`ScreenshotAnswer`](ScreenshotAnswer/README.md) — an independent macOS
  menu-bar app for local screenshot OCR, image/audio questions, and LM Studio.
- [`SubtitleGapFiller`](SubtitleGapFiller/README.md) — an independent Chromium
  extension that matches visible transcripts to fill-in-the-blank questions.

Each experiment documents its own verification limits. Package tests and build
checks do not by themselves prove camera, microphone, screen-capture, signing,
or real-image behavior on another Mac.

## Build

```sh
xcodebuild -project pomegranate/pomegranate.xcodeproj -scheme pomegranate -destination 'platform=macOS' build
```

## Test

```sh
xcodebuild test -project pomegranate/pomegranate.xcodeproj -scheme pomegranate -destination 'platform=macOS' -skip-testing:pomegranateUITests
```

Camera, microphone, sandbox, and signing entitlements may require normal Xcode/macOS permission prompts.

## Optional Neural TTS

The neural TTS helper uses a local Python virtual environment that is not committed.

```sh
scripts/bootstrap-neural-tts.sh
scripts/start-neural-tts.sh
```

The optional setup uses third-party software and models, including Qwen3-TTS,
Irodori-TTS, and mlx-audio. These components and model weights are installed or
downloaded separately and are not bundled with Pomegranate. See
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for license information.

## Optional LaMa Underpaint Beta

Arils always applies a deterministic low-frequency neck and side-reveal repair.
The hidden coverage is derived from the maximum supported head pose, with an
overlap that keeps the repair-mask boundary underneath the moving head.
For a newly built Standard or 2D Quality avatar, an optional localhost LaMa
helper can refine only those narrow hidden backing regions. It does not run
during animation, and a missing or failed helper falls back to the standard
repair without failing the rig build.

```sh
scripts/bootstrap-lama-inpainting.sh
scripts/start-lama-inpainting.sh
```

Then enable `LaMa Underpaint BETA` in Pomegranate Settings > General and rebuild
the imported character. The setting is off by default. Images are sent only to
`127.0.0.1:8123`; LaMa, its Python wrapper, and model weights are installed or
downloaded separately and are not bundled with Pomegranate. See
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Optional Arils Setting with AI

Choose `Setting with AI` beside `Prototype` to prepare an assisted Arils workflow. The wizard asks whether a front image or front plus three-quarter reference is available, which Ollama/Codex/Claude Code reviewer should inspect face-marker alignment, and whether LaMa is appropriate for the detected memory. It then opens the existing Rigging editor.

In the face-alignment sheet, `Suggest with AI` requests corrected head, eye, and mouth rectangles. The result is geometry-validated and shown over the source image. It cannot build or save anything by itself: inspect or fine-tune the markers, then press `Approve AI alignment and build`. External providers require an image-send confirmation, and their normal command/file/permission approvals remain active. See [`docs/ARILS_AI_OPERATIONS.md`](docs/ARILS_AI_OPERATIONS.md) for the versioned wire contract.

## Optional Codex Agent Mode

Pomegranate stays sandboxed and connects to a Codex App Server running on localhost. Start it from a trusted workspace:

```sh
cd /path/to/your/workspace
codex app-server --listen ws://127.0.0.1:4500
```

This integration is verified against `codex-cli 0.142.0`. Codex currently marks its WebSocket App Server transport as experimental, so retest the connection when upgrading the CLI.

In Pomegranate Settings, choose `Pome brain`, enter the same WebSocket URL, and select the workspace folder. Manual routing lets you choose On-device or Codex for the next message. Automatic routing keeps ordinary conversation on-device and sends file, app, command, and development requests to Codex.

Codex starts in a `read-only` sandbox with `on-request` approvals and the user as reviewer. Pomegranate shows approval cards before commands, file changes, or additional access are granted.

## Optional Claude Code Agent Mode

Pomegranate also stays sandboxed when using Claude Code. A small standard-library Python bridge, started explicitly by the user, launches the installed Claude Code CLI in the selected workspace and streams visible reply text back over localhost:

```sh
python3 scripts/claude_code_bridge.py --listen http://127.0.0.1:4510
```

Install and authenticate Claude Code separately before starting the bridge. Bridge startup and session/error streaming have been smoke-tested against Claude Code 2.1.199; a successful model turn still requires an account or API key allowed to use Claude Code. In Pomegranate Settings > Brain, enter the same bridge URL, choose the workspace folder, and select Claude Code manually or as the automatic external agent.

The bridge uses Claude Code print mode with `stream-json` and a dedicated MCP permission-prompt tool. It does not inherit user/project/local allow rules, so unresolved commands and file changes wait for a Pomegranate approval card. Declining denies that tool call; cancelling the Pomegranate response terminates the CLI turn and releases any pending approval. The bridge binds only to loopback and never receives or stores Claude credentials; authentication remains owned by the installed CLI. Messages and selected workspace context can still be sent by Claude Code to Anthropic according to the user's Claude account and settings.

Antigravity remains represented in the provider model but is not connected yet.

## Release Notes

Before publishing or cutting a release, read [docs/PUBLISHING.md](docs/PUBLISHING.md).

## License

Pomegranate is available under the [MIT License](LICENSE). Optional Neural TTS
and LaMa software and models remain subject to their respective licenses; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Things Pomegranate Cannot Do

Pomegranate cannot:

* play games with this app.
* become Spider-Man.
* pay your taxes.
* replace your therapist.
* explain every strange movement.
* guarantee that every strange movement is intentional.

At least not in v1.1.

## Bug Reports

If you find a bug:

1. Please do not tell me.
2. Try fixing it yourself.
3. Realize that was a terrible idea.
4. Please tell me.

Bug reports are welcome.

## Notes From The Developer

This is my first public GitHub project.

I am still learning GitHub, release management, and open-source development in general.

If something looks unusual, there is a reasonable chance that I simply do not know what I am doing yet.

Thank you for your patience.
