# Publishing Pomegranate v1.1

This checklist is for publishing Pomegranate on GitHub.

## 1. Decide What You Are Publishing

- Publish source code only, not local build products.
- Keep generated local folders out of Git: `.pomegranate-tts/`, `logs/`, `DerivedData/`, `.build/`, `__pycache__/`, `xcuserdata/`.
- Do not publish personal Xcode user state, local app data, saved pets, or screenshots that reveal private desktop content.
- Decide a license before making the repository public. Without a license, people can view the code but do not have clear permission to reuse it.

## 2. Privacy And Secret Check

Run these from the repository root before the first commit:

```sh
./ScreenshotAnswer/scripts/check-public-safety.sh

rg -n --hidden --glob '!**/.git/**' --glob '!**/.pomegranate-tts/**' --glob '!**/*.png' --glob '!**/*.xcuserstate' '(API[_-]?K[E]Y|S[E]CRET|T[O]KEN|P[A]SSWORD|sk-[A-Za-z0-9_-]+|ghp_[A-Za-z0-9_]+|github_pat_[A-Za-z0-9_]+|/(Users|home)/|YOUR_LOCAL_USERNAME|DEVELOPMENT_TEAM = [A-Z0-9]+)'
```

Expected result for public files: no real secrets, no personal home paths, no personal names, and no Apple Development Team ID.

If a real secret ever appears in Git history, deleting it from the latest commit is not enough. Rotate the secret and rewrite/remove the history before publishing.

## 3. Git Setup

If this folder is not already a Git repository:

```sh
git init
git add .
git status
```

Review `git status` carefully. Files that should not be staged include:

- `.pomegranate-tts/`
- `logs/`
- `.DS_Store`
- `xcuserdata/`
- `*.xcuserstate`
- `__pycache__/`
- `*.pyc`
- `ScreenshotAnswer/Support/Signing.local`
- `ScreenshotAnswer/dist/`
- signing files such as `*.p12`, `*.cer`, `*.p8`, `*.pem`, and `*.key`

Then commit:

```sh
git commit -m "Release Pomegranate v1.1"
```

## 4. GitHub Repository

Create a new GitHub repository named `pomegranate`.

Recommended settings for a public release:

- Visibility: private first, then switch to public after checking the pushed repository.
- README: do not auto-generate if you are pushing this existing README.
- `.gitignore`: do not auto-generate if you are pushing this existing `.gitignore`.
- License: choose intentionally.

Push the release branch:

```sh
git switch -c Pomegranate-release-v1.1
git push -u origin Pomegranate-release-v1.1
```

## 5. GitHub Release

After pushing, create a GitHub release:

- Tag: `v1.1.0`
- Title: `Pomegranate v1.1`
- Notes: mention that this is a research-oriented macOS SwiftUI application.
- Attach binaries only if you have intentionally built, signed, and checked them.

## 6. Final Pre-Public Checklist

- Build succeeds locally.
- Unit tests pass or known failures are written in the release notes.
- No personal Apple Team ID is in `project.pbxproj`.
- `./ScreenshotAnswer/scripts/check-public-safety.sh` passes.
- No personal author comments remain in source files.
- No local virtual environment or generated caches are included.
- README accurately says this is a prototype.
- License choice is deliberate.
