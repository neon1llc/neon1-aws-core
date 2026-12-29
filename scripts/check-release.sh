#!/usr/bin/env bash

# scripts/check-release.sh - Check that the changelog names a version and, for a version tag, that the tag is that version, on main.
# Usage: scripts/check-release.sh [TAG]   (run in the repository, with origin/main fetched; no TAG checks the changelog alone)

set -euo pipefail

top=$(sed -n 's/^## v\([0-9][0-9.]*[0-9a-z.-]*\).*/\1/p' CHANGELOG.md | head -1)
[ -n "$top" ] || { echo "::error::CHANGELOG.md names no version"; exit 1; }
tag="${1:-}"
if [ -z "$tag" ]; then echo "the changelog's newest version is v$top"; exit 0; fi

[ "$tag" = "v$top" ] || { echo "::error::The tag is $tag but the changelog's newest version is v$top"; exit 1; }
git merge-base --is-ancestor HEAD origin/main || { echo "::error::$tag is not on main"; exit 1; }
echo "release $tag"
