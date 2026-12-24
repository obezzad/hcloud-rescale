#!/bin/bash
# Rescale one server to $TARGET once $TARGET is orderable in $LOCATION. Keeps disk size (reversible).
set -euo pipefail
api() { curl -sf -m 30 -H "Authorization: Bearer $HCLOUD_TOKEN" -H "Content-Type: application/json" "$@"; }
B=https://api.hetzner.cloud/v1
cur=$(api $B/servers/$SERVER_ID | jq -r .server.server_type.name)
if [ "$cur" = "$TARGET" ]; then echo "already $TARGET"; exit 0; fi
avail=$(api "$B/server_types?name=$TARGET" | jq -r --arg l "$LOCATION" '.server_types[0].locations[]|select(.name==$l)|.available')
echo "current=$cur $TARGET@$LOCATION available=$avail"
[ "$avail" = "true" ] || exit 0
wait_action() { # id
  for i in $(seq 1 90); do
    s=$(api $B/actions/$1 | jq -r .action.status)
    [ "$s" = success ] && return 0
    [ "$s" = error ] && { echo "action $1 failed"; return 1; }
    sleep 5
  done; return 1; }
st=$(api $B/servers/$SERVER_ID | jq -r .server.status)
if [ "$st" != off ]; then
  wait_action $(api -X POST $B/servers/$SERVER_ID/actions/shutdown | jq -r .action.id) || true
  for i in $(seq 1 24); do
    [ "$(api $B/servers/$SERVER_ID | jq -r .server.status)" = off ] && break; sleep 5; done
  if [ "$(api $B/servers/$SERVER_ID | jq -r .server.status)" != off ]; then
    wait_action $(api -X POST $B/servers/$SERVER_ID/actions/poweroff | jq -r .action.id)
  fi
fi
if ! wait_action $(api -X POST -d "{\"server_type\":\"$TARGET\",\"upgrade_disk\":false}" $B/servers/$SERVER_ID/actions/change_type | jq -r .action.id); then
  echo "change_type failed; powering back on"
  api -X POST $B/servers/$SERVER_ID/actions/poweron >/dev/null
  exit 1
fi
wait_action $(api -X POST $B/servers/$SERVER_ID/actions/poweron | jq -r .action.id)
echo "done: $TARGET"
