#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./lib.sh
. "${SCRIPT_DIR}/lib.sh"

load_env
write_rendered_env_files

log "rendered ${POSTGRES_ENV_FILE}"
log "rendered ${MATTERMOST_ENV_FILE}"
