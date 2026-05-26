#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./lib.sh
. "${SCRIPT_DIR}/lib.sh"

recreate=false

while [ "$#" -gt 0 ]; do
  case "$1" in
    --recreate)
      recreate=true
      ;;
    *)
      die "unknown option: $1"
      ;;
  esac
  shift
done

"${SCRIPT_DIR}/check-prereqs.sh" --require-system
load_env
ensure_dirs
ensure_network
"${SCRIPT_DIR}/render-env.sh"

if "${recreate}"; then
  remove_container_if_present "${MATTERMOST_CONTAINER_NAME}"
  remove_container_if_present "${POSTGRES_CONTAINER_NAME}"
fi

start_postgres_container
if ! wait_for_postgres; then
  die "postgres never became ready; inspect logs with scripts/logs.sh postgres"
fi

start_mattermost_container
if ! wait_for_mattermost; then
  die "mattermost never became ready; inspect logs with scripts/logs.sh mattermost"
fi

log "stack is up at http://127.0.0.1:${APP_PORT}"
