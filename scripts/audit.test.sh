#!/usr/bin/env bash

# scripts/audit.test.sh - Runs audit.sh in a small repository with a stand-in for npm: when a known flaw stops a deploy, and
# when it only warns. Usage: bash scripts/audit.test.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/repo/site" "$work/repo/dns" "$work/repo/account"
printf '#!/usr/bin/env bash\necho "npm $*"\nexit "${FLAW:-0}"\n' >"$work/bin/npm"
chmod +x "$work/bin/npm"
export PATH="$work/bin:$PATH"
cd "$work/repo"
for file in site/main.tf dns/main.tf account/main.tf package.json package-lock.json; do echo one >"$file"; done
git init -q
save() { git add -A && git -c user.name=test -c user.email=test@example.com -c core.hooksPath=/dev/null -c commit.gpgSign=false commit -qm "$1"; }
save one
git -c tag.gpgSign=false tag v1.0.0

# passes|stops <what> <words the output must have> [VAR=value]...
run() {
  local want=$1 what=$2 words=$3 out got=passes; shift 3
  out=$(env -u ROLLBACK "$@" bash "$here/audit.sh" 2>&1) || got=stops
  if [ "$got" != "$want" ] || [[ "$out" != *"$words"* ]]; then echo "not ok: $what ($got): $out"; exit 1; fi
  echo "ok: $what"
}
run passes "no flaw" "npm audit --audit-level=high"
run stops "an ordinary deploy with a flaw" "npm audit" FLAW=1
run stops "an empty rollback, as an ordinary deploy sends" "npm audit" FLAW=1 ROLLBACK=
run passes "going back with a flaw, with a warning" "::warning::" FLAW=1 ROLLBACK=v1.0.0
run stops "a release that doesn't exist" "::error::" FLAW=1 ROLLBACK=v9.9.9
run stops "a name that isn't a release" "::error::" FLAW=1 ROLLBACK=HEAD
echo two >site/main.tf
run passes "a file changed in the folder but not in the commit" "::warning::" FLAW=1 ROLLBACK=v1.0.0
git checkout -q -- site
echo two >account/main.tf
save two
run passes "a file deploy.yml doesn't ship" "::warning::" FLAW=1 ROLLBACK=v1.0.0
for file in site/main.tf dns/main.tf package-lock.json; do
  echo two >"$file"
  save "$file"
  run stops "new work marked as going back: $file" "::error::" FLAW=1 ROLLBACK=v1.0.0
  echo one >"$file"
  save "$file again"
done
