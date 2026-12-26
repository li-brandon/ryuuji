#!/bin/sh
# Cuts a release: bumps the version, commits, tags vX.Y.Z, and pushes.
# Pushing the tag starts .github/workflows/release.yml, which builds the app
# and publishes it as a GitHub Release.
#
#   scripts/release.sh 0.2.0
set -eu

cd "$(dirname "$0")/.."
PBXPROJ=Ryuuji.xcodeproj/project.pbxproj

die() { echo "error: $*" >&2; exit 1; }

VERSION="${1:-}"
echo "$VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || die "usage: scripts/release.sh X.Y.Z"
TAG="v$VERSION"

[ "$(git branch --show-current)" = main ] || die "releases are cut from main"
[ -z "$(git status --porcelain)" ] || die "working tree has uncommitted changes"
git fetch --quiet --tags origin
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || die "main is not in sync with origin/main; pull or push first"
! git rev-parse --quiet --verify "refs/tags/$TAG" >/dev/null || die "tag $TAG already exists"

CURRENT=$(sed -n 's/.*MARKETING_VERSION = \(.*\);/\1/p' "$PBXPROJ" | sort -u)
BUILD=$(sed -n 's/.*CURRENT_PROJECT_VERSION = \(.*\);/\1/p' "$PBXPROJ" | sort -u)
[ "$(echo "$CURRENT" | wc -l)" -eq 1 ] || die "targets disagree on MARKETING_VERSION: $CURRENT"
[ "$(echo "$BUILD" | wc -l)" -eq 1 ] || die "targets disagree on CURRENT_PROJECT_VERSION: $BUILD"
# Pad to X.Y.Z so 0.1 and 0.1.0 compare as equal.
CURRENT_XYZ=$(echo "$CURRENT" | awk -F. '{ printf "%d.%d.%d", $1, $2, $3 }')
[ "$(printf '%s\n%s\n' "$CURRENT_XYZ" "$VERSION" | sort -V | tail -n 1)" = "$VERSION" ] && [ "$CURRENT_XYZ" != "$VERSION" ] \
    || die "$VERSION is not newer than the current version $CURRENT"
NEXT_BUILD=$((BUILD + 1))

echo "Releasing $TAG (version $CURRENT -> $VERSION, build $BUILD -> $NEXT_BUILD)"
printf "Commit, tag, and push to origin? [y/N] "
read -r answer
[ "$answer" = y ] || [ "$answer" = Y ] || die "aborted"

sed -i '' \
    -e "s/MARKETING_VERSION = $CURRENT;/MARKETING_VERSION = $VERSION;/" \
    -e "s/CURRENT_PROJECT_VERSION = $BUILD;/CURRENT_PROJECT_VERSION = $NEXT_BUILD;/" \
    "$PBXPROJ"

git commit --quiet -m "chore: 🔖 Release $TAG" -- "$PBXPROJ"
git tag -a "$TAG" -m "Ryuuji $VERSION"
git push --quiet --atomic origin main "$TAG"

echo "Pushed $TAG. Follow the build: gh run watch \$(gh run list --workflow release.yml --limit 1 --json databaseId --jq '.[0].databaseId')"
