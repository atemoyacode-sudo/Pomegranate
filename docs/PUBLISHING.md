# Publishing Pomegranate Beta v0.2.0

This checklist is for the first public GitHub release.

## 1. Decide What You Are Publishing

- Publish source code only, not local build products.
- Keep generated local folders out of Git: `.pomegranate-tts/`, `logs/`, `DerivedData/`, `.build/`, `__pycache__/`, `xcuserdata/`.
- Do not publish personal Xcode user state, local app data, saved pets, or screenshots that reveal private desktop content.
- Decide a license before making the repository public. Without a license, people can view the code but do not have clear permission to reuse it.

## 2. Privacy And Secret Check

Run these from the repository root before the first commit:

```sh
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

Then commit:

```sh
git commit -m "Release Pomegranate beta v0.2.0"
```

## 4. GitHub Repository

Create a new GitHub repository named `pomegranate` or `pomegranate-beta`.

Recommended settings for a first public beta:

- Visibility: private first, then switch to public after checking the pushed repository.
- README: do not auto-generate if you are pushing this existing README.
- `.gitignore`: do not auto-generate if you are pushing this existing `.gitignore`.
- License: choose intentionally.

Push:

```sh
git branch -M main
git remote add origin git@github.com:YOUR_ACCOUNT/YOUR_REPOSITORY.git
git push -u origin main
```

## 5. GitHub Release

After pushing, create a GitHub release:

- Tag: `v0.2.0-beta`
- Title: `Pomegranate Beta v0.2.0`
- Notes: mention that this is a macOS SwiftUI prototype, not a stable product.
- Attach binaries only if you have intentionally built, signed, and checked them.

## 6. Final Pre-Public Checklist

- Build succeeds locally.
- Unit tests pass or known failures are written in the release notes.
- No personal Apple Team ID is in `project.pbxproj`.
- No personal author comments remain in source files.
- No local virtual environment or generated caches are included.
- README accurately says this is a prototype.
- License choice is deliberate.
