#!/bin/bash
# Print one path to a newly created, synthetic Workspace Relay QA fixture.
# No apps, servers, browser URLs, or network requests are started.
set -euo pipefail
umask 077
temp_base="${TMPDIR:-/tmp}"
fixture="$(mktemp -d "${temp_base%/}/workspace-relay-qa.XXXXXXXX")"

cleanup_on_failure() {
  local status=$?
  if [[ $status -ne 0 ]]; then rm -rf -- "$fixture"; fi
}
trap cleanup_on_failure EXIT

# Do not inherit a checkout override, global config, templates or hooks.
for key in "${!GIT_@}"; do unset "$key"; done
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

for repo in relay-alpha relay-beta; do
  mkdir -p "$fixture/$repo/ui" "$fixture/$repo/services"
  git -C "$fixture/$repo" -c init.templateDir= init --quiet
  git -C "$fixture/$repo" remote add origin "https://example.test/workspace-relay-fixtures/$repo"
  printf '# %s\n\nSynthetic local QA repository. Do not push it.\n' "$repo" > "$fixture/$repo/README.md"
  printf '// Synthetic UI file for %s\n' "$repo" > "$fixture/$repo/ui/shared.swift"
  printf '// Synthetic service file for %s\n' "$repo" > "$fixture/$repo/services/shared.swift"
  printf '<!doctype html>\n<meta charset="utf-8">\n<title>%s workspace test</title>\n<h1>%s local QA</h1>\n' \
    "$repo" "$repo" > "$fixture/$repo/index.html"
done

printf '%s\n' "$fixture"
