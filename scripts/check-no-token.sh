#!/bin/sh
# Fails if a built Ryuuji.app carries a TMDB token. Release builds must ship without one;
# each user adds their own in Settings.
#
#   scripts/check-no-token.sh path/to/Ryuuji.app
set -eu

APP="${1:?usage: scripts/check-no-token.sh path/to/Ryuuji.app}"
[ -d "$APP" ] || { echo "error: $APP is not an app bundle" >&2; exit 1; }

status=0

TOKEN=$(/usr/libexec/PlistBuddy -c 'Print :TMDBToken' "$APP/Contents/Info.plist" 2>/dev/null || true)
if [ -n "$TOKEN" ] && [ "$TOKEN" != '$(TMDB_TOKEN)' ]; then
    echo "error: Info.plist TMDBToken is set" >&2
    status=1
fi

# TMDB read access tokens are JWTs, which start with the base64 of '{"alg":'.
if grep -rla 'eyJhbGciOi' "$APP" >&2; then
    echo "error: the files above contain what looks like a TMDB token" >&2
    status=1
fi

[ "$status" -eq 0 ] && echo "No TMDB token in $APP"
exit "$status"
