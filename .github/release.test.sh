#!/usr/bin/env bash

# .github/release.test.sh - What .github/release.sh lets through and what it stops, with GitHub's CLI replaced by a stand-in.
# The same file in every neon1 repository that deploys: change all of them together.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir "$work/bin" "$work/repo"
sha256sum --version >/dev/null 2>&1 || { printf '#!/bin/sh\nexec shasum -a 256 "$@"\n' > "$work/bin/sha256sum"; chmod +x "$work/bin/sha256sum"; }
cat > "$work/bin/gh" <<'G'
#!/usr/bin/env bash
# TAGS holds "tag commit" lines, HEAD_OF_MAIN main's commit, and RUN what a planning run was
echo "$*" >> "$CALLS"
if [ -n "${GH_FAILS:-}" ]; then exit 1; fi
case "$2" in
  */git/matching-refs/tags/*) want=${2##*/}; if grep -q "^$want " <<<"${TAGS:-}"; then echo "refs/tags/$want"; fi ;;
  */commits/refs/tags/*) grep "^${2##*/} " <<<"$TAGS" | cut -d' ' -f2 ;;
  */commits/tags/*) echo "No commit found for SHA" >&2; exit 1 ;;  # as GitHub answers
  */commits/main) echo "$HEAD_OF_MAIN" ;;
  */actions/runs/*) echo "$RUN" ;;
  */git/tags) echo tag-object ;;
  */git/commits) echo recorded ;;
  */merges) if [ "${MERGE:-}" = conflict ]; then exit 1; fi; echo "${MERGE:-}" ;;
  */commits/*) echo "tree-of-${2##*/}" | sed 's/-same$//' ;;
  view) exit 1 ;;
esac
G
chmod +x "$work/bin/gh"; cd "$work/repo"
git init -q; git config user.name t; git config user.email t@example.com; git commit -q --allow-empty -m one; git tag v1.0.0
echo built > file; git add file; git commit -qm two
GITHUB_SHA=$(git rev-parse HEAD)
export PATH="$work/bin:$PATH" CALLS="$work/calls" GITHUB_SHA HEAD_OF_MAIN="$GITHUB_SHA" GITHUB_REF=refs/heads/main GITHUB_REPOSITORY=neon1llc/x GITHUB_RUN_ID=7
export RUNNER_TEMP="$work" GITHUB_OUTPUT="$work/output" GITHUB_STEP_SUMMARY="$work/summary" GH_TOKEN=x TAGS="v1.0.0 aaa"
fail() { echo "FAIL $1"; cat "$work/out"; exit 1; }
yes() { local name=$1; shift; if env "$@" > "$work/out" 2>&1; then echo "ok   $name"; else fail "$name"; fi; }
no() { local name=$1; shift; if env "$@" > "$work/out" 2>&1; then fail "$name"; else echo "ok   $name"; fi; }
r="$here/release.sh"

printf '# Changelog\n\n## Unreleased\n\n## v1.1.0 - 2026-12-29\n\n- New.\n\n## v1.0.0\n\n- First.\n' > CHANGELOG.md
yes "a new version may be released" "$r" version
[ "$(cat "$work/out")" = v1.1.0 ] || fail "the version is printed"
yes "so may one already tagged on this commit" TAGS="v1.1.0 $GITHUB_SHA" "$r" version
no "one tagged on another commit may not" TAGS="v1.1.0 bbb" "$r" version
yes "unless it's being restored" TAGS="v1.1.0 bbb" "$r" version v1.1.0
no "a restore must match the changelog" TAGS="v1.0.0 bbb" "$r" version v1.0.0
no "a restore needs a release" "$r" version v1.1.0
no "a commit main has left behind is refused" HEAD_OF_MAIN=ccc "$r" version
no "another branch is refused" GITHUB_REF=refs/heads/dev "$r" version
yes "a commit main has yet to reach can be checked first" HEAD_OF_MAIN=ccc "$r" next
no "one whose version is taken can't pass" HEAD_OF_MAIN=ccc TAGS="v1.1.0 bbb" "$r" next
no "a failed read is not 'no tag'" GH_FAILS=1 "$r" version
printf '## Unreleased\n\n- Waiting.\n\n## v1.1.0\n' > CHANGELOG.md; no "waiting entries stop a release" "$r" version
printf '## v1.1.0 (unreleased)\n' > CHANGELOG.md; no "so does a version not yet dated" "$r" version
printf '# Changelog\n' > CHANGELOG.md; no "so does a changelog with no version" "$r" version

one=$("$r" files file); [[ "$one" =~ ^[0-9a-f]{20}$ ]] || fail "the code is 20 characters"
[ "$one" = "$("$r" files file)" ] || fail "the same files give the same code"
[ "$one" != "$(GITHUB_SHA=other "$r" files file)" ] || fail "another commit gives another code"
echo changed > file; [ "$one" != "$("$r" files file)" ] || fail "changed files give another code"
echo "ok   the code follows the commit and the files"

yes "an approval is offered" "$r" offer "$one" 2
[ "$(cat "$work/approval.txt")" = "7-$one 2" ] || fail "the approval is saved"
grep -q "two" "$work/summary" || fail "the commits are listed"
good=".github/workflows/deploy.yml workflow_dispatch main $GITHUB_SHA success"
yes "a finished plan is approved" RUN="$good" "$r" approved "7-$one"
grep -qx "code=$one" "$work/output" || fail "its code is passed on"
no "a failed plan isn't" RUN="${good/success/failure}" "$r" approved "7-$one"
no "nor another commit's" RUN="${good/$GITHUB_SHA/bbb}" "$r" approved "7-$one"
no "nor another workflow's" RUN="${good/deploy.yml/ci.yml}" "$r" approved "7-$one"
no "nor one started by a push" RUN="${good/workflow_dispatch/push}" "$r" approved "7-$one"
no "nor one main has moved past" RUN="$good" HEAD_OF_MAIN=ccc "$r" approved "7-$one"
no "nor any other text" RUN="$good" "$r" approved "7-$one; true"

printf '## v1.1.0 - 2026-12-29\n\n- New.\n\n## v1.0.0\n\n- First.\n' > CHANGELOG.md; : > "$CALLS"
yes "what shipped is tagged" "$r" publish
grep -q "git/refs -f ref=refs/tags/v1.1.0 -f sha=tag-object" "$CALLS" || fail "the tag is made"
if ! grep -q "Released 2026-12-29" "$CALLS" || ! grep -q -- "- New" "$CALLS" || grep -q -- "- First" "$CALLS"; then fail "the notes are this version's"; fi
: > "$CALLS"; yes "a restored release keeps its tag" TAGS="v1.1.0 bbb" "$r" publish
if grep -q "git/refs" "$CALLS"; then fail "a tag was moved"; fi

: > "$CALLS"; yes "a dev that already has main is left alone" "$r" sync deploy
if grep -q "workflow run" "$CALLS"; then fail "nothing is deployed"; fi
: > "$CALLS"; yes "main is merged into dev" MERGE="new old" "$r" sync deploy
grep -q "workflow run deploy.yml -R neon1llc/x --ref dev" "$CALLS" || fail "and dev deploys it"
: > "$CALLS"; yes "a merge that changes no file starts no deploy" MERGE="new new-same" "$r" sync deploy
if grep -q "workflow run" "$CALLS"; then fail "nothing is deployed"; fi
no "a merge that conflicts says so" MERGE=conflict "$r" sync deploy
: > "$CALLS"; yes "a release put back leaves dev's files alone" TAGS="v1.1.0 bbb" "$r" sync deploy
grep -q "parents\[\]=.* -f parents\[\]=$GITHUB_SHA" "$CALLS" && grep -q "PATCH repos/neon1llc/x/git/refs/heads/dev -f sha=recorded" "$CALLS" || fail "the merge is recorded"
if grep -Eq "/merges|workflow run" "$CALLS"; then fail "dev's files were changed"; fi
