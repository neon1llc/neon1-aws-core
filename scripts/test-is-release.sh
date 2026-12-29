#!/usr/bin/env bash

# scripts/test-is-release.sh - Prove that only a push to main with an untagged version counts as a release. Part of make test.

set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
git init -q "$tmp/tags"
git -C "$tmp/tags" -c core.hooksPath=/dev/null -c user.name=test -c user.email=test@example.com commit -q --allow-empty -m one
git -C "$tmp/tags" tag v0.1.0
mkdir "$tmp/repo"

# expect NAME WANTED CHANGELOG MAIN_PUSH TAGS_FROM
expect() {
  printf '%b' "$3" > "$tmp/repo/CHANGELOG.md"
  got=$(CHANGELOG_DIR="$tmp/repo" TAGS_FROM="$5" "$here/is-release.sh" "$4" 2>/dev/null) || got=error
  [ "$got" = "$2" ] || { echo "is-release: $1: expected $2, got $got" >&2; exit 1; }
}
expect 'a new version on main' release=true '## Unreleased\n\n## v0.2.0 - 2026-01-01\n\n## v0.1.0\n' true "$tmp/tags"
expect 'a push to main with no new version' release=false '## Unreleased\n\n- x\n\n## v0.1.0\n' true "$tmp/tags"
expect 'a new version that is not on main' release=false '## v0.2.0\n\n## v0.1.0\n' false "$tmp/tags"
expect 'tags that can not be read' error '## v0.2.0\n' true "$tmp/missing"
expect 'no version at all' error '## Unreleased\n' true "$tmp/tags"
echo 'is-release: 5 cases hold'
