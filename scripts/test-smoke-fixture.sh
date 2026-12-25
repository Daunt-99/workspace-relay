#!/bin/bash
# Check the synthetic fixture without starting an application or server.
set -euo pipefail
dir="$(cd "$(dirname "$0")" && pwd)"
fixture="$(bash "$dir/create-smoke-fixture.sh")"
trap 'rm -rf -- "$fixture"' EXIT
[[ -d "$fixture/relay-alpha/.git" && -d "$fixture/relay-beta/.git" ]]
for repo in relay-alpha relay-beta; do
  root="$(git -C "$fixture/$repo/ui" rev-parse --show-toplevel)"
  [[ "$(cd "$root" && pwd -P)" == "$(cd "$fixture/$repo" && pwd -P)" ]]
  [[ -f "$fixture/$repo/ui/shared.swift" && -f "$fixture/$repo/services/shared.swift" ]]
  grep -Fq "<title>$repo workspace test</title>" "$fixture/$repo/index.html"
  [[ "$(git -C "$fixture/$repo" config --local --get remote.origin.url)" == "https://example.test/workspace-relay-fixtures/$repo" ]]
done
printf 'Synthetic fixture contains two independent Git roots and local test pages.\n'
