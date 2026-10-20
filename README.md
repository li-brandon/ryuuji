# Ryuuji

A native macOS app (SwiftUI + SwiftData) for tracking the shows, movies, and anime you want to watch and have watched. Inspired by [Taiga](https://taiga.moe), but shares no code with it. Metadata comes from [TMDB](https://www.themoviedb.org).

## Requirements

- macOS 27
- Xcode 27
- A free TMDB account

## Setup

1. **Get a TMDB token.** Sign in at themoviedb.org, open *Settings > API*, and copy the **API Read Access Token** (the long one, not the short "API Key").
2. **Create your secrets file.**
   ```sh
   cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig
   ```
   Paste the token after `TMDB_TOKEN = `. `Config/Secrets.xcconfig` is git-ignored.
3. **Build and run.** Open `Ryuuji.xcodeproj` and press Cmd-R, or build from the terminal:
   ```sh
   xcodebuild -project Ryuuji.xcodeproj -scheme Ryuuji -derivedDataPath build build
   open build/Build/Products/Debug/Ryuuji.app
   ```

Without a token the app still builds and runs; search will tell you a token is missing.

## Install

```sh
scripts/install.sh
```

This builds a Release copy, quits Ryuuji if it's running, and replaces `/Applications/Ryuuji.app`. Run it again whenever you want to update the installed app. Your library is kept between installs.

To install a published build instead, download `Ryuuji-X.Y.Z.zip` from [Releases](https://github.com/li-brandon/ryuuji/releases), unzip it, and move `Ryuuji.app` to `/Applications`. Releases are ad-hoc signed, not notarized, so macOS blocks the first launch: open *System Settings > Privacy & Security* and click **Open Anyway**, or run `xattr -dr com.apple.quarantine /Applications/Ryuuji.app`.

## Releasing

```sh
scripts/release.sh 0.2.0
```

Run this on an up-to-date `main`. It bumps `MARKETING_VERSION` and the build number, commits, tags `v0.2.0`, and pushes. The tag starts the Release workflow, which runs the tests, builds a Release copy, and publishes `Ryuuji-0.2.0.zip` as a GitHub Release with notes generated from the merged PRs.

The workflow needs the TMDB token as a repository secret (one-time setup):

```sh
gh secret set TMDB_TOKEN
```

The token ends up in the released app's Info.plist, as it does in local builds, so anyone who downloads a release can read it.

## Tests

```sh
xcodebuild -project Ryuuji.xcodeproj -scheme Ryuuji -derivedDataPath build test
```

## Project layout

- `Ryuuji/` contains app sources. The Xcode project syncs this folder automatically, so new files need no project edits.
- `RyuujiTests/` contains unit tests (Swift Testing).
- `Config/` contains build configuration and the secrets template.
- `openspec/` contains specs and change proposals.

## Attribution

This product uses the TMDB API but is not endorsed or certified by TMDB.
