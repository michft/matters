#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./lib.sh
. "${SCRIPT_DIR}/lib.sh"

"${SCRIPT_DIR}/check-prereqs.sh" --require-system
load_env

log "container system"
container system status

printf '\n'
log "network"
if network_exists "${NETWORK_NAME}"; then
  container network list --format json | python3 -c 'import json,sys; name=sys.argv[1]; data=json.load(sys.stdin); matches=[n for n in data if n.get("id")==name]; print(json.dumps(matches, indent=2))' "${NETWORK_NAME}"
else
  printf 'network %s not found\n' "${NETWORK_NAME}"
fi

printf '\n'
log "stack containers"
container list --all --format json | python3 -c 'import json,sys; names=set(sys.argv[1:]); data=json.load(sys.stdin); rows=[]; 
for item in data:
    ident=item.get("configuration", {}).get("id") or item.get("id")
    if ident in names:
        rows.append({"id": ident, "status": item.get("status"), "ip": ", ".join(net.get("ipv4Address","") for net in item.get("networks", []))})
print(json.dumps(rows, indent=2))' "${POSTGRES_CONTAINER_NAME}" "${MATTERMOST_CONTAINER_NAME}"
