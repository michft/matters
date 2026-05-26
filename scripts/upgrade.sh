#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./lib.sh
. "${SCRIPT_DIR}/lib.sh"

"${SCRIPT_DIR}/check-prereqs.sh" --require-system
load_env
"${SCRIPT_DIR}/render-env.sh"

log "pulling ${POSTGRES_IMAGE_REF}"
# shellcheck disable=SC2086
container image pull $(image_flags_for_service postgres) "${POSTGRES_IMAGE_REF}"

log "pulling ${MATTERMOST_IMAGE_REF}"
# shellcheck disable=SC2086
container image pull $(image_flags_for_service mattermost) "${MATTERMOST_IMAGE_REF}"

"${SCRIPT_DIR}/up.sh" --recreate
