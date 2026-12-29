#!/usr/bin/env bash
# scripts/check-signup-guard-pair.sh - Fails if signup-guard-dev/ and signup-guard-prod/ differ in anything but
# their environment's name. Comments don't count.
# Usage: scripts/check-signup-guard-pair.sh   (make test)
set -euo pipefail
cd "$(dirname "$0")/.."

plain() { cat "$1"/*.tf | sed -E '/^[[:space:]]*#/d; s/(dev|prod)/ENV/g'; }

diff <(plain signup-guard-dev) <(plain signup-guard-prod) || {
  echo "signup-guard-dev/ and signup-guard-prod/ differ; make the same change in both"
  exit 1
}
