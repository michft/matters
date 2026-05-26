#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./lib.sh
. "${SCRIPT_DIR}/lib.sh"

archive_path="${1:-}"
confirm=false

if [ -z "${archive_path}" ]; then
  die "usage: scripts/restore.sh /path/to/archive.tar.gz --yes"
fi

shift || true

while [ "$#" -gt 0 ]; do
  case "$1" in
    --yes)
      confirm=true
      ;;
    *)
      die "usage: scripts/restore.sh /path/to/archive.tar.gz --yes"
      ;;
  esac
  shift
done

[ -f "${archive_path}" ] || die "backup archive not found: ${archive_path}"
"${confirm}" || die "restore is destructive; rerun with --yes"

if [ -f "${ENV_FILE}" ]; then
  load_env
  if container system status >/dev/null 2>&1; then
    "${SCRIPT_DIR}/down.sh" || true
  fi
fi

log "restoring ${archive_path} into ${REPO_ROOT}"
tar -xzf "${archive_path}" -C "${REPO_ROOT}"

if [ -f "${GENERATED_DIR}/backup.env.local" ]; then
  mv "${GENERATED_DIR}/backup.env.local" "${ENV_FILE}"
fi

log "restore complete"
