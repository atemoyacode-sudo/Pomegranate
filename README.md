# Pomegranate Beta v0.1.0

Pomegranate is a SwiftUI macOS prototype for an "awkward motion AI" companion: a small character that feels hesitant, alive, and responsive to simple state, voice, camera, and pet-window interactions.

This is an early beta/prototype, not a polished product. The project intentionally keeps the motion bridge readable: AI/core state flows through Cherry Connection before it reaches the renderers, and camera/microphone input stays inside trilobite Engine.

## What Works

- SwiftUI shape-only prototype character.
- Four prepared official image characters.
- Lightweight floating pet window.
- Idle, thinking, listening, and surprised motion states.
- Optional microphone listening reaction.
- Optional camera face-position gaze and close-face surprise.
- Manual image rigging for imported illustrations.
- Save/load rig JSON and save a local floating pet.
- Local Ollama-style conversation scaffolding.
- Optional local neural TTS server scripts.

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

## Public Beta Notes

Before publishing or cutting a release, read [docs/PUBLISHING.md](docs/PUBLISHING.md).

## Things Pomegranate Cannot Do

Pomegranate cannot:

* play games with this app.
* become Spider-Man.
* pay your taxes.
* replace your therapist.
* explain every strange movement.
* guarantee that every strange movement is intentional.

At least not in beta v0.1.0.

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

