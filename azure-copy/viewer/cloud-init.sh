#!/usr/bin/env bash
# cloud-init.sh - Runs once on the viewing VM. The delete timer is set first, so a later failure can't leave the VM up.
set -euxo pipefail

cat > /usr/local/bin/delete-me <<'DELETE'
#!/usr/bin/env bash
# Deletes this VM's resource group with the VM's own identity; retries until Azure accepts
set -euo pipefail
meta() { curl -sf -H Metadata:true "http://169.254.169.254/metadata/$1"; }
for _ in $(seq 60); do
  sub=$(meta 'instance/compute/subscriptionId?api-version=2021-02-01&format=text') &&
    token=$(meta 'identity/oauth2/token?api-version=2018-02-01&resource=https://management.azure.com/' | python3 -c 'import json,sys; print(json.load(sys.stdin)["access_token"])') &&
    curl -sf -X DELETE -H "Authorization: Bearer $token" -H 'Content-Length: 0' \
      "https://management.azure.com/subscriptions/$sub/resourcegroups/@GROUP@?api-version=2021-04-01" && exit 0
  sleep 60
done
exit 1
DELETE
chmod +x /usr/local/bin/delete-me
# A timer written to disk, at a fixed time, so a restart doesn't lose it
cat > /etc/systemd/system/delete-me.service <<'UNIT'
[Unit]
Wants=network-online.target
After=network-online.target
[Service]
Type=oneshot
ExecStart=/usr/local/bin/delete-me
UNIT
cat > /etc/systemd/system/delete-me.timer <<UNIT
[Timer]
OnCalendar=$(date -u -d '+@HOURS@ hours' '+%Y-%m-%d %H:%M:%S') UTC
Persistent=true
[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload
systemctl enable --now delete-me.timer

sysctl -w vm.max_map_count=262144
apt-get update
apt-get install -y docker.io docker-compose-v2
