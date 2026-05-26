#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./lib.sh
. "${SCRIPT_DIR}/lib.sh"

follow=false
boot=false
target="mattermost"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --follow)
      follow=true
      ;;
    --boot)
      boot=true
      ;;
    postgres|mattermost)
      target="$1"
      ;;
    *)
      die "usage: scripts/logs.sh [postgres|mattermost] [--follow] [--boot]"
      ;;
  esac
  shift
done

load_env

case "${target}" in
  postgres) container_name="${POSTGRES_CONTAINER_NAME}" ;;
  mattermost) container_name="${MATTERMOST_CONTAINER_NAME}" ;;
  *) die "unknown target: ${target}" ;;
esac

container_exists "${container_name}" || die "container not found: ${container_name}"

args=()
if "${boot}"; then
  args+=(--boot)
fi
if "${follow}"; then
  args+=(--follow)
fi

container logs "${args[@]}" "${container_name}"
