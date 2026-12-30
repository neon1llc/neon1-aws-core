#!/usr/bin/env bash

# scripts/test-check-release.sh - Prove that only main's newest version passes, on the commit its tag names. Part of make test.

set -euo pipefail
check="$(cd "$(dirname "$0")" && pwd)/check-release.sh"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q .
commit() { git -c core.hooksPath=/dev/null -c user.name=test -c user.email=test@example.com commit -q --allow-empty -m "$1"; }
printf '## Unreleased\n\n## v0.2.0 - 2026-01-01\n\n## v0.1.0\n' > CHANGELOG.md
git add CHANGELOG.md
commit one
git update-ref refs/remotes/origin/main HEAD

pass() { "$check" "$2" >/dev/null || { echo "check-release: $1 should pass" >&2; exit 1; }; }
fail() { ! "$check" "$2" >/dev/null || { echo "check-release: $1 should fail" >&2; exit 1; }; }
pass 'no tag' ''
pass 'the newest version, on main' v0.2.0
fail 'an older version' v0.1.0
fail 'a version the changelog does not name' v0.3.0
git tag v0.2.0
pass 'a retry on the tagged commit' v0.2.0
commit two
fail 'a commit that is not on main' v0.2.0
git update-ref refs/remotes/origin/main HEAD
fail 'a tag on an earlier commit' v0.2.0
printf '## v0.3.0\n' > CHANGELOG.md; git add CHANGELOG.md; commit three
git update-ref refs/remotes/origin/main HEAD
git checkout -q v0.2.0
fail 'an old release run again' v0.2.0
printf '## Unreleased\n' > CHANGELOG.md
fail 'a changelog with no version' ''
echo 'check-release: 9 cases hold'
