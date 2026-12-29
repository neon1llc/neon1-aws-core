#!/usr/bin/env bash

# scripts/check-release.sh - Check that the changelog names a version and, for a release, that it's the newest on main and tagged here if anywhere.
# Usage: scripts/check-release.sh [VERSION]   (run in the repository, with origin/main and tags fetched; no VERSION checks the changelog alone)

set -euo pipefail

newest() { sed -n 's/^## v\([0-9][0-9.]*[0-9a-z.-]*\).*/v\1/p' | sed -n 1p; }

top=$(newest < CHANGELOG.md)
[ -n "$top" ] || { echo "::error::CHANGELOG.md names no version"; exit 1; }
version="${1:-}"
if [ -z "$version" ]; then echo "the changelog's newest version is $top"; exit 0; fi

[ "$version" = "$top" ] || { echo "::error::The release is $version but the changelog's newest version is $top"; exit 1; }
git merge-base --is-ancestor HEAD origin/main || { echo "::error::$version is not on main"; exit 1; }
# Running an old release again would put site and DNS back
[ "$(git show origin/main:CHANGELOG.md | newest)" = "$version" ] || { echo "::error::main has a newer version than $version"; exit 1; }
# A tag on another commit means that main moved on without a new version, and that commit would be left out
if tagged=$(git rev-parse -q --verify "refs/tags/$version^{commit}") && [ "$tagged" != "$(git rev-parse HEAD)" ]; then
  echo "::error::$version is tagged on another commit; give this one a new version"; exit 1
fi
echo "release $version"
