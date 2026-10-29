# Ryuuji

A native macOS app (SwiftUI + SwiftData) for tracking the shows, movies, and anime you want to watch and have watched. Inspired by [Taiga](https://taiga.moe), but shares no code with it. Metadata comes from [TMDB](https://www.themoviedb.org).

## Requirements

- macOS 27
- Xcode 27
- A free TMDB account

## TMDB token

Ryuuji doesn't ship with a TMDB token; everyone uses their own free one. Sign in at themoviedb.org, open *Settings > API*, and copy the **API Read Access Token** (the long one, not the short "API Key"). Then open Ryuuji's *Settings > TMDB* (Cmd-,), paste it, and click **Save**. Ryuuji checks it with TMDB and stores it in your Keychain.

Without a token the app still runs; search, adding titles and refresh tell you a token is missing.

## Setup

1. **Build and run.** Open `Ryuuji.xcodeproj` and press Cmd-R, or build from the terminal:
   ```sh
   xcodebuild -project Ryuuji.xcodeproj -scheme Ryuuji -derivedDataPath build build
   open build/Build/Products/Debug/Ryuuji.app
   ```
2. **Add your token** in *Settings > TMDB* as above.

For development you can instead bake a token into your local builds, so fresh in-memory stores and new machines work without the Settings step:

```sh
cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig
```

Paste the token after `TMDB_TOKEN = `. `Config/Secrets.xcconfig` is git-ignored, and a token saved in Settings takes its place. Release builds never include it.

## Install

```sh
scripts/install.sh
```

This builds a Release copy, quits Ryuuji if it's running, and replaces `/Applications/Ryuuji.app`. Run it again whenever you want to update the installed app. Your library is kept between installs.

To install a published build instead, download `Ryuuji-X.Y.Z.zip` from [Releases](https://github.com/li-brandon/ryuuji/releases), unzip it, and move `Ryuuji.app` to `/Applications`. Releases are ad-hoc signed, not notarized, so macOS blocks the first launch: open *System Settings > Privacy & Security* and click **Open Anyway**, or run `xattr -dr com.apple.quarantine /Applications/Ryuuji.app`. Then add your [TMDB token](#tmdb-token). After you update to a new release, macOS may ask once whether Ryuuji can use its Keychain item; click **Always Allow**.

## Releasing

```sh
scripts/release.sh 0.2.0
```

Run this on an up-to-date `main`. It bumps `MARKETING_VERSION` and the build number, commits, tags `v0.2.0`, and pushes. The tag starts the Release workflow, which runs the tests, builds a Release copy, and publishes `Ryuuji-0.2.0.zip` as a GitHub Release with notes generated from the merged PRs.

Release builds contain no TMDB token. The workflow builds with an empty `Secrets.xcconfig` and runs `scripts/check-no-token.sh` on the app, which fails the release if a token turns up anywhere in the bundle. Run it yourself on any build before sharing it:

```sh
scripts/check-no-token.sh build/Build/Products/Release/Ryuuji.app
```

## Tests

```sh
xcodebuild -project Ryuuji.xcodeproj -scheme Ryuuji -derivedDataPath build test
```

## Export to Ryuuji Web

1. In the macOS app, choose **File > Export Library…**.
2. Choose a location and save the JSON file. The default name is `ryuuji-library-YYYY-MM-DD.json`.
3. Ryuuji Web import is coming in LIB-420 and is not yet available. Once available, open the library import flow and select the saved JSON file.

The file includes your titles, cached metadata, list fields, and watch history. It contains no TMDB token or service preferences. It uses version 1 of the shared `ryuuji-library` format.

## Project layout

- `Ryuuji/` contains app sources. The Xcode project syncs this folder automatically, so new files need no project edits.
- `RyuujiTests/` contains unit tests (Swift Testing).
- `Config/` contains build configuration and the secrets template.
- `openspec/` contains specs and change proposals.

## Attribution

This product uses the TMDB API but is not endorsed or certified by TMDB.
