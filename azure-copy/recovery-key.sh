#!/usr/bin/env bash
# recovery-key.sh - Makes production's recovery key, once, in your own Terminal window on the Mac.
# The private key goes to the clipboard for Bitwarden and is never shown here or written to disk.
# The public key, which can only lock, goes into azure-copy-prod/terraform.tfvars.
set -euo pipefail
cd "$(dirname "$0")"
[ -t 0 ] || { echo "Run this yourself in a Terminal window"; exit 1; }
[ -d job/node_modules ] || (cd job && npm ci --omit=dev --silent)
VARS=../azure-copy-prod/terraform.tfvars
trap 'printf "" | pbcopy' EXIT

pair=$(cd job && node --input-type=module -e "import { generateIdentity, identityToRecipient } from 'age-encryption'; const key = await generateIdentity(); console.log(key + ' ' + await identityToRecipient(key))")
KEY=${pair% *}
PUBLIC=${pair#* }

printf %s "$KEY" | pbcopy
cat <<'STEPS'
The recovery key is on the clipboard.
  1. Bitwarden: new secure note "neon1 Azure production recovery key". Paste, and save.
  2. Open the saved note and copy the key onto paper by hand. Keep the paper with your recovery sheet.
  3. Type it back from the paper below. Nothing shows as you type; capitals don't matter.
STEPS
while :; do
  read -rsp "Key from paper: " typed
  echo
  [ "$(printf %s "$typed" | tr -d ' ' | tr a-z A-Z)" = "$KEY" ] && break
  echo "That doesn't match. Check the paper and try again."
done

touch "$VARS"
sed -i '' '/^age_recipient/d' "$VARS"
echo "age_recipient = \"$PUBLIC\"" >>"$VARS"
echo "Both copies are good. Public key saved: $PUBLIC"
