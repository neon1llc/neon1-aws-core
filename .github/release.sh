#!/usr/bin/env bash

# .github/release.sh - What every production deploy from GitHub does the same way: name the version, print an approval, check it, and tag what shipped.
#
# Production takes two runs of deploy.yml on main. The first changes nothing and prints an approval. The second takes it and ships
# the same commit, files, and plan, or stops. Once the live check passes, the changelog's version is tagged and its notes published.
#
# Usage: .github/release.sh version [tag being restored]   prints the version this commit releases, or stops
#        .github/release.sh next [tag being restored]      the same check on a commit main hasn't moved to yet
#        .github/release.sh files <path>...                prints a code for this commit and every file under those paths
#        .github/release.sh offer <code> <changes>         prints the approval and what it covers; <changes> counts AWS settings changed
#        .github/release.sh approved <approval>            stops unless it's a finished plan of this commit; sets run= and code=
#        .github/release.sh publish                        tags the version and publishes its notes
#        .github/release.sh sync [deploy]                  merges main into dev; with deploy, starts dev's own deploy when that changed its files
# Needs GH_TOKEN and GitHub Actions' own variables. The same file in every neon1 repository that deploys: change all of them together.
set -euo pipefail

stop() { echo "::error::$1"; exit 1; }
repo="repos/${GITHUB_REPOSITORY:?}"
sha="${GITHUB_SHA:?}"
summary() { cat >> "${GITHUB_STEP_SUMMARY:-/dev/null}"; }

# The commit a version's tag names, or nothing when there's no such tag. A failed read stops here, so it's never taken for "no tag"
tagged() {
  local found
  found=$(gh api "$repo/git/matching-refs/tags/$1" --jq ".[] | select(.ref == \"refs/tags/$1\") | .ref") || return 1
  if [ -n "$found" ]; then gh api "$repo/commits/refs/tags/$1" --jq .sha; fi
}

on_newest_main() {
  local head
  head=$(gh api "$repo/commits/main" --jq .sha) || stop "Could not read main"
  if [ "${GITHUB_REF:-}" != refs/heads/main ] || [ "$head" != "$sha" ]; then stop "This isn't the newest commit on main. Start again on main"; fi
}

# The changelog's newest version. Entries still under Unreleased belong to no version, so they stop a release
version() {
  local waiting top at
  waiting=$(awk '/^## /{on = tolower($2) == "unreleased"; next} on && NF' CHANGELOG.md)
  if [ -n "$waiting" ]; then stop "CHANGELOG.md has entries under Unreleased. Give them a version"; fi
  top=$(grep -E '^## v[0-9]' CHANGELOG.md | head -1 || true)
  [[ "$top" =~ ^##\ (v[0-9]+\.[0-9]+\.[0-9]+)(\ -\ [0-9]{4}-[0-9]{2}-[0-9]{2})?$ ]] || stop "CHANGELOG.md's newest entry isn't a dated version: ${top:-none}"
  top=${BASH_REMATCH[1]}
  at=$(tagged "$top") || stop "Could not read the tags"
  # An earlier release's files carry its version, so its tag is already on another commit
  if [ -n "${1:-}" ]; then
    if [ "$1" != "$top" ] || [ -z "$at" ]; then stop "The changelog says $top, not a restored $1"; fi
  elif [ -n "$at" ] && [ "$at" != "$sha" ]; then
    stop "$top is already released from another commit. Give this one a new version"
  fi
  echo "$top"
}

files() {
  { echo "$sha"; find "$@" -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum; } | sha256sum | cut -c1-20
}

offer() {
  local approval="${GITHUB_RUN_ID:?}-${1:?}" last
  last=$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || true)
  {
    echo "### Nothing has changed yet"
    echo
    if [ -n "$last" ]; then
      echo "Commits since $last:"; echo; echo '````'; git log --no-merges --format='%h %s' "$last..HEAD" | head -100; echo '````'; echo
    fi
    echo "To ship exactly this, run the workflow again on main with this approval:"; echo; echo "\`$approval\`"
  } | summary
  echo "::notice title=Approval::$approval"
  printf '%s %s\n' "$approval" "${2:?}" > "${RUNNER_TEMP:?}/approval.txt"
}

approved() {
  local run code was
  [[ "${1:-}" =~ ^([0-9]+)-([0-9a-f]{20})$ ]] || stop "That isn't an approval. Run this without one first, and paste what it prints"
  run=${BASH_REMATCH[1]} code=${BASH_REMATCH[2]}
  on_newest_main
  was=$(gh api "$repo/actions/runs/$run" --jq '[(.path | split("@")[0]), .event, .head_branch, .head_sha, .conclusion] | join(" ")') || stop "Could not read run $run"
  [ "$was" = ".github/workflows/deploy.yml workflow_dispatch main $sha success" ] || stop "Run $run isn't a finished plan of this commit on main. Plan again"
  printf 'run=%s\ncode=%s\n' "$run" "$code" >> "${GITHUB_OUTPUT:?}"
}

publish() {
  local version at tag notes
  version=$(grep -oE '^## v[0-9]+\.[0-9]+\.[0-9]+' CHANGELOG.md | head -1 | cut -c4-)
  at=$(tagged "$version") || stop "Could not read the tags"
  if [ -z "$at" ]; then
    tag=$(gh api "$repo/git/tags" -f tag="$version" -f message="$version" -f object="$sha" -f type=commit \
      -f 'tagger[name]=github-actions[bot]' -f 'tagger[email]=41898282+github-actions[bot]@users.noreply.github.com' --jq .sha)
    gh api "$repo/git/refs" -f ref="refs/tags/$version" -f sha="$tag" >/dev/null
    echo "Tagged $version" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
  fi
  if gh release view "$version" -R "$GITHUB_REPOSITORY" >/dev/null 2>&1; then echo "$version already has its notes"; return; fi
  # The notes are the changelog entry. It's live and tagged by now, so a failure here only warns
  notes=$(awk -v v="$version" '$0 ~ "^## " {on = $2 == v; if (on && $4) print "Released " $4 "."; next} on' CHANGELOG.md)
  gh release create "$version" -R "$GITHUB_REPOSITORY" --verify-tag --title "$version" --notes "$notes" "$@" \
    || echo "::warning::$version has no release notes yet"
}

# Dev always holds what production runs, a fix made straight on main too. Merged, never forced. A push made with this workflow's
# token starts nothing, so dev's deploy is started here
sync() {
  local version at merged before after dev
  version=$(grep -oE '^## v[0-9]+\.[0-9]+\.[0-9]+' CHANGELOG.md | head -1 | cut -c4-)
  at=$(tagged "$version") || stop "Could not read the tags"
  # An earlier release was put back on main. Dev keeps its newer files and only records the merge, so its next release brings them back
  if [ -n "$at" ] && [ "$at" != "$sha" ]; then
    dev=$(gh api "$repo/commits/dev" --jq .sha)
    after=$(gh api "$repo/commits/$dev" --jq .commit.tree.sha)
    merged=$(gh api "$repo/git/commits" -f message="Merge main into dev, keeping dev's files" -f tree="$after" -f "parents[]=$dev" -f "parents[]=$sha" --jq .sha)
    gh api -X PATCH "$repo/git/refs/heads/dev" -f sha="$merged" >/dev/null
    echo "$version was put back, so dev keeps its own files" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
    return
  fi
  merged=$(gh api "$repo/merges" -f base=dev -f head="$sha" -f commit_message="Merge main into dev" --jq '[.sha, .parents[0].sha] | join(" ")') \
    || stop "Production is live, but main could not be merged into dev. Merge it by hand"
  if [ -z "$merged" ]; then echo "dev already has main"; return; fi
  before=$(gh api "$repo/commits/${merged#* }" --jq .commit.tree.sha)
  after=$(gh api "$repo/commits/${merged% *}" --jq .commit.tree.sha)
  echo "main is merged into dev" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
  if [ "${1:-}" = deploy ] && [ "$before" != "$after" ]; then gh workflow run deploy.yml -R "$GITHUB_REPOSITORY" --ref dev; fi
}

command="${1:-}"; shift || true
case "$command" in
  version) on_newest_main; version "$@" ;;
  next) version "$@" ;;
  files | offer | approved | publish | sync) "$command" "$@" ;;
  *) echo "Usage: .github/release.sh version|next|files|offer|approved|publish|sync" >&2; exit 2 ;;
esac
