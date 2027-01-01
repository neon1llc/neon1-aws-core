#!/usr/bin/env bash

# scripts/audit.sh - Stops on a known serious flaw in the build tools. Going back to a release is the one exception: it warns
# and goes on, so an unrelated advisory can't keep a broken version live. `make audit` runs it.
#
# ROLLBACK=<tag> marks going back, and counts only when what deploy.yml ships, and the tools that build it, are that release's own
# files. The commit is compared, not the folder, because terraform init may add to its lock files. Anything else stops as usual.
set -euo pipefail

if npm audit --audit-level=high; then exit 0; fi
tag="${ROLLBACK:-}"
if [ -z "$tag" ]; then exit 1; fi

if [[ ! "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || ! git diff --quiet "refs/tags/$tag" HEAD -- site dns package.json package-lock.json; then
  echo "::error::The build tools have a known serious flaw, and these aren't the files of a release called ${tag//[^A-Za-z0-9._-]/?}, so this isn't going back"
  exit 1
fi
echo "::warning::The build tools have a known serious flaw. Going on, because this goes back to $tag"
