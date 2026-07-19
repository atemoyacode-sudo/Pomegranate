# Pomegranate v1.1 Beta 1

Pomegranate is a SwiftUI macOS prototype for an "awkward motion AI" companion: a small character that feels hesitant, alive, and responsive to simple state, voice, camera, and pet-window interactions.

Pomegranate is an evolving research-oriented application rather than a polished commercial product. The project intentionally keeps the motion bridge readable: AI/core state flows through Cherry Connection before it reaches the renderers, and camera/microphone input stays inside trilobite Engine.

## v1.1 Beta 1

- Adds Arils 2D Quality and experimental 3D Quality rendering. 3D Quality is a
  depth-assisted 2.5D effect with horizontal and vertical head motion, not a
  reconstructed 3D model.
- Improves automatic face layout review, subject selection, head/neck seam
  repair, and hidden-region coverage for imported illustrations.
- Adds optional localhost LaMa underpainting and Pet Evasion betas. Both are off
  by default and retain non-ML or stationary fallbacks.

Imported illustrations vary considerably, so extreme poses can still expose a
seam or distorted detail. Rebuild an existing Arils avatar to apply the latest
rigging and underpaint improvements.

## What Works

- SwiftUI shape-only prototype character.
- Four prepared official image characters.
- Optional Pet Evasion beta that moves the floating pet away from an approaching pointer, then returns home (off by default).
- Idle, thinking, listening, and surprised motion states.
- Optional microphone listening reaction.
- Optional camera face-position gaze and close-face surprise.
- Manual image rigging for imported illustrations.
- Save/load rig JSON and save a local floating pet.
- Local Ollama-style conversation scaffolding.
- Local/on-device and external-agent routing with Codex App Server support.
- Per-action approval cards for Codex commands, file changes, and extra permissions.
- Fixed personalities for official characters and an editable personality for imported characters.
- Optional local neural TTS server scripts.
- Optional LaMa underpaint beta for imported Arils characters (off by default).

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

## Optional Codex Agent Mode

Pomegranate stays sandboxed and connects to a Codex App Server running on localhost. Start it from a trusted workspace:

```sh
cd /path/to/your/workspace
codex app-server --listen ws://127.0.0.1:4500
```

This integration is verified against `codex-cli 0.142.0`. Codex currently marks its WebSocket App Server transport as experimental, so retest the connection when upgrading the CLI.

In Pomegranate Settings, choose `Pome brain`, enter the same WebSocket URL, and select the workspace folder. Manual routing lets you choose On-device or Codex for the next message. Automatic routing keeps ordinary conversation on-device and sends file, app, command, and development requests to Codex.

Codex starts in a `read-only` sandbox with `on-request` approvals and the user as reviewer. Pomegranate shows approval cards before commands, file changes, or additional access are granted. Claude Code and Antigravity are represented in the provider model but are not connected in this first implementation.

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

At least not in v1.1 Beta 1.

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

Also, I am still a student.

Thank you for your patience.
