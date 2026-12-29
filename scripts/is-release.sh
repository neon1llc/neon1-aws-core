#!/usr/bin/env bash

# scripts/is-release.sh - Say whether this push is a release: main, with a changelog version that has no tag yet.
# Usage: scripts/is-release.sh true|false   (true for a push to main; prints release=true or release=false)
# TAGS_FROM names another repository to read tags from, for the test.

set -euo pipefail
cd "${CHANGELOG_DIR:-$(dirname "$0")/..}"

top=$(sed -n 's/^## v\([0-9][0-9.]*[0-9a-z.-]*\).*/\1/p' CHANGELOG.md | head -1)
[ -n "$top" ] || { echo "::error::CHANGELOG.md names no version" >&2; exit 1; }

# ls-remote answers 0 for a tag that exists and 2 for one that doesn't. Anything else is a failure to ask, never a release
found=0
git ls-remote --exit-code --tags "${TAGS_FROM:-https://github.com/neon1llc/neon1-aws-core.git}" "refs/tags/v$top" >/dev/null || found=$?
case "$found" in
  0) release=false; echo "v$top is already released" >&2 ;;
  2) release="${1:?true or false}"; echo "v$top has no tag yet" >&2 ;;
  *) echo "::error::Could not read the release tags" >&2; exit 1 ;;
esac
echo "release=$release"
