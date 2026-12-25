#!/bin/bash
# Inspect the built bundle without launching it or requesting any permissions.
set -euo pipefail

app="${1:?Usage: bash scripts/check-app-bundle.sh /path/to/WorkspaceRelay.app}"
plist="$app/Contents/Info.plist"
frameworks="$app/Contents/Frameworks"

fail() { printf 'Bundle smoke check failed: %s\n' "$*" >&2; exit 1; }
get_key() { /usr/libexec/PlistBuddy -c "Print :$1" "$plist"; }

[[ -f "$plist" ]] || fail "Info.plist is missing"
/usr/bin/plutil -lint "$plist" >/dev/null
executable="$(get_key CFBundleExecutable)" || fail "CFBundleExecutable is missing"
[[ -x "$app/Contents/MacOS/$executable" ]] || fail "app executable is missing"
[[ "$(get_key LSUIElement)" == "true" ]] || fail "the app should be an agent with no Dock icon"
[[ "$(get_key LSMinimumSystemVersion)" == "13.0" ]] || fail "the app must still support macOS 13.0"
[[ -d "$frameworks/WorkspaceCore.framework" ]] || fail "WorkspaceCore.framework is missing"
[[ -d "$frameworks/Sparkle.framework" ]] || fail "Sparkle.framework is missing"
[[ ! -e "$frameworks/Sparkle" ]] || fail "a second Sparkle copy was embedded"
if get_key SUFeedURL >/dev/null 2>&1 || get_key SUPublicEDKey >/dev/null 2>&1; then
  fail "the development build must not be configured for Sparkle updates"
fi
printf 'Bundle smoke check passed. No app was launched.\n'
