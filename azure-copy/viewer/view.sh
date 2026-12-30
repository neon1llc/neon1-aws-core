#!/usr/bin/env bash
# view.sh - A viewing session on this machine or on a short-lived Azure VM.
#   ./view.sh local <storage-account>     open    ./view.sh stop     close and delete everything local
#   ./view.sh azure <storage-account>     create the VM, load it, and tunnel to it (it deletes itself after 3 hours)
#   ./view.sh delete                      delete the VM now
set -euo pipefail
cd "$(dirname "$0")"

ENVIRONMENT=${ENVIRONMENT:-dev}
GROUP=neon1-view-$ENVIRONMENT
HOURS=${HOURS:-3}

# Dev's private key is in this Mac's Keychain; production's is only in Bitwarden and on paper, so it is asked for
fetch() {
  local key
  if ! key=$(security find-generic-password -s "neon1-azure-copy-$ENVIRONMENT-age" -w 2>/dev/null); then
    read -rsp "Recovery key (from Bitwarden): " key
    echo
  fi
  AGE_KEY=$key node fetch.mjs "$1"
}

load() {
  docker compose up -d
  until curl -sf localhost:5601/api/status | grep -q '"level":"available"'; do sleep 5; done
  python3 -I dashboards.py
}

case "${1:-}" in
  local)
    fetch "$2"
    load
    ;;
  stop)
    docker compose down -v
    rm -rf logs
    ;;
  azure)
    # Whatever happens, no readable logs stay on this Mac
    trap 'rm -rf logs' EXIT
    fetch "$2"
    me=$(curl -sf https://checkip.amazonaws.com)
    az group create -n "$GROUP" -l eastus -o none
    # The VM removes its whole resource group, and can touch nothing else
    az vm create -g "$GROUP" -n view --image Ubuntu2404 --size "${SIZE:-Standard_D2s_v4}" --os-disk-size-gb 64 \
      --assign-identity --role Contributor --scope "$(az group show -n "$GROUP" --query id -o tsv)" \
      --admin-username neon1 --generate-ssh-keys --nsg-rule NONE --custom-data <(sed "s/@HOURS@/$HOURS/; s/@GROUP@/$GROUP/" cloud-init.sh) -o none
    az network nsg rule create -g "$GROUP" --nsg-name viewNSG -n ssh --priority 100 --source-address-prefixes "$me/32" \
      --destination-port-ranges 22 --access Allow --protocol Tcp -o none
    # Backstop an hour after the VM's own timer: stop billing for compute if the delete fails
    az vm auto-shutdown -g "$GROUP" -n view --time "$(python3 -I -c 'import sys,datetime as d; print((d.datetime.now(d.timezone.utc)+d.timedelta(hours=int(sys.argv[1])+1)).strftime("%H%M"))' "$HOURS")" -o none
    host=neon1@$(az vm show -d -g "$GROUP" -n view --query publicIps -o tsv)
    ssh=(ssh -o StrictHostKeyChecking=accept-new)
    "${ssh[@]}" "$host" 'cloud-init status --wait >/dev/null'
    scp -r compose.yaml logstash.conf dashboards.py logs "$host:"
    "${ssh[@]}" "$host" 'sudo docker compose up -d && until curl -sf localhost:5601/api/status | grep -q "\"level\":\"available\""; do sleep 5; done && python3 -I dashboards.py'
    rm -rf logs
    echo "Open http://localhost:5601/app/dashboards#/view/neon1-logs (Ctrl-C closes the tunnel; ./view.sh delete removes the VM)"
    "${ssh[@]}" -N -L 5601:localhost:5601 "$host"
    ;;
  delete)
    az group delete -n "$GROUP" --yes
    ;;
  *)
    sed -n '2,5p' "$0"
    exit 1
    ;;
esac
