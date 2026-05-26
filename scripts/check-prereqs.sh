#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./lib.sh
. "${SCRIPT_DIR}/lib.sh"

require_running=false

while [ "$#" -gt 0 ]; do
  case "$1" in
    --require-system)
      require_running=true
      ;;
    *)
      die "unknown option: $1"
      ;;
  esac
  shift
done

require_command container
require_command python3
require_command curl
require_command tar

if "${require_running}"; then
  ensure_container_system_running
fi

log "prereqs look good"
