#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./lib.sh
. "${SCRIPT_DIR}/lib.sh"

delete=false

while [ "$#" -gt 0 ]; do
  case "$1" in
    --delete)
      delete=true
      ;;
    *)
      die "unknown option: $1"
      ;;
  esac
  shift
done

"${SCRIPT_DIR}/check-prereqs.sh" --require-system
load_env

for name in "${MATTERMOST_CONTAINER_NAME}" "${POSTGRES_CONTAINER_NAME}"; do
  if container_exists "${name}" && container_is_running "${name}"; then
    log "stopping ${name}"
    container stop "${name}" >/dev/null
  fi
done

if "${delete}"; then
  for name in "${MATTERMOST_CONTAINER_NAME}" "${POSTGRES_CONTAINER_NAME}"; do
    if container_exists "${name}"; then
      log "deleting ${name}"
      container delete "${name}" >/dev/null
    fi
  done
fi

log "stack is down"
