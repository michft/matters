#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./lib.sh
. "${SCRIPT_DIR}/lib.sh"

output_path=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --output)
      shift
      [ "$#" -gt 0 ] || die "--output requires a path"
      output_path="$1"
      ;;
    *)
      die "usage: scripts/backup.sh [--output /path/to/archive.tar.gz]"
      ;;
  esac
  shift
done

load_env
ensure_dirs

if [ -z "${output_path}" ]; then
  output_path="${BACKUPS_DIR}/matters-$(date +%Y%m%d-%H%M%S).tar.gz"
fi

mkdir -p "$(dirname "${output_path}")"

env_temp="${GENERATED_DIR}/backup.env.local"
env_temp_rel=".generated/backup.env.local"
cp "${ENV_FILE}" "${env_temp}"

log "writing backup ${output_path}"
COPYFILE_DISABLE=1 tar -czf "${output_path}" \
  -C "${REPO_ROOT}" \
  "${env_temp_rel}" \
  "${POSTGRES_DATA_PATH#${REPO_ROOT}/}" \
  "${MATTERMOST_CONFIG_PATH#${REPO_ROOT}/}" \
  "${MATTERMOST_DATA_PATH#${REPO_ROOT}/}" \
  "${MATTERMOST_LOGS_PATH#${REPO_ROOT}/}" \
  "${MATTERMOST_PLUGINS_PATH#${REPO_ROOT}/}" \
  "${MATTERMOST_CLIENT_PLUGINS_PATH#${REPO_ROOT}/}" \
  "${MATTERMOST_BLEVE_INDEXES_PATH#${REPO_ROOT}/}"

rm -f "${env_temp}"

log "backup complete"
