#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./lib.sh
. "${SCRIPT_DIR}/lib.sh"

pull_images=false

while [ "$#" -gt 0 ]; do
  case "$1" in
    --pull)
      pull_images=true
      ;;
    *)
      die "unknown option: $1"
      ;;
  esac
  shift
done

"${SCRIPT_DIR}/check-prereqs.sh"
load_env
ensure_container_system_running
ensure_dirs
ensure_network
"${SCRIPT_DIR}/render-env.sh"

if "${pull_images}"; then
  log "pulling ${POSTGRES_IMAGE_REF}"
  # shellcheck disable=SC2086
  container image pull $(image_flags_for_service postgres) "${POSTGRES_IMAGE_REF}"

  log "pulling ${MATTERMOST_IMAGE_REF}"
  # shellcheck disable=SC2086
  container image pull $(image_flags_for_service mattermost) "${MATTERMOST_IMAGE_REF}"
fi

log "host init complete"
