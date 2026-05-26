#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
ENV_FILE="${ENV_FILE:-${REPO_ROOT}/.env.local}"
GENERATED_DIR="${REPO_ROOT}/.generated"
POSTGRES_ENV_FILE="${GENERATED_DIR}/postgres.env"
MATTERMOST_ENV_FILE="${GENERATED_DIR}/mattermost.env"
BACKUPS_DIR="${REPO_ROOT}/backups"

log() {
  printf '==> %s\n' "$*"
}

warn() {
  printf 'Warning: %s\n' "$*" >&2
}

die() {
  printf 'Error: %s\n' "$*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

repo_path() {
  case "$1" in
    /*) printf '%s\n' "$1" ;;
    *) printf '%s/%s\n' "${REPO_ROOT}" "${1#./}" ;;
  esac
}

bool_is_true() {
  case "${1:-}" in
    1|true|TRUE|yes|YES|on|ON) return 0 ;;
    *) return 1 ;;
  esac
}

load_env() {
  [ -f "${ENV_FILE}" ] || die "missing ${ENV_FILE}. Copy env.example to .env.local first."

  set -a
  # shellcheck source=/dev/null
  . "${ENV_FILE}"
  set +a

  : "${TZ:=UTC}"
  : "${NETWORK_NAME:=mattermost}"
  : "${POSTGRES_CONTAINER_NAME:=postgres}"
  : "${MATTERMOST_CONTAINER_NAME:=mattermost}"
  : "${POSTGRES_IMAGE_TAG:=18-alpine}"
  : "${MATTERMOST_IMAGE:=mattermost-enterprise-edition}"
  : "${MATTERMOST_IMAGE_TAG:=11.7.0}"
  : "${POSTGRES_CONTAINER_ARCH:=arm64}"
  : "${MATTERMOST_CONTAINER_ARCH:=arm64}"
  : "${POSTGRES_USE_ROSETTA:=false}"
  : "${MATTERMOST_USE_ROSETTA:=false}"
  : "${POSTGRES_MEMORY:=16G}"
  : "${MATTERMOST_MEMORY:=4G}"
  : "${POSTGRES_DATA_PATH:=./volumes/db/var/lib/postgresql/data}"
  : "${MATTERMOST_CONFIG_PATH:=./volumes/app/mattermost/config}"
  : "${MATTERMOST_DATA_PATH:=./volumes/app/mattermost/data}"
  : "${MATTERMOST_LOGS_PATH:=./volumes/app/mattermost/logs}"
  : "${MATTERMOST_PLUGINS_PATH:=./volumes/app/mattermost/plugins}"
  : "${MATTERMOST_CLIENT_PLUGINS_PATH:=./volumes/app/mattermost/client/plugins}"
  : "${MATTERMOST_BLEVE_INDEXES_PATH:=./volumes/app/mattermost/bleve-indexes}"
  : "${POSTGRES_USER:=mmuser}"
  : "${POSTGRES_PASSWORD:=mmuser_password}"
  : "${POSTGRES_DB:=mattermost}"
  : "${APP_PORT:=8065}"
  : "${CALLS_PORT:=8443}"
  : "${MM_SQLSETTINGS_DRIVERNAME:=postgres}"
  : "${MM_BLEVESETTINGS_INDEXDIR:=/mattermost/bleve-indexes}"
  : "${MM_SERVICESETTINGS_SITEURL:=http://localhost:${APP_PORT}}"

  if [ -z "${MM_SQLSETTINGS_DATASOURCE:-}" ]; then
    MM_SQLSETTINGS_DATASOURCE="postgres://${POSTGRES_USER}:${POSTGRES_PASSWORD}@${POSTGRES_CONTAINER_NAME}:5432/${POSTGRES_DB}?sslmode=disable&connect_timeout=10"
  fi

  POSTGRES_DATA_PATH="$(repo_path "${POSTGRES_DATA_PATH}")"
  MATTERMOST_CONFIG_PATH="$(repo_path "${MATTERMOST_CONFIG_PATH}")"
  MATTERMOST_DATA_PATH="$(repo_path "${MATTERMOST_DATA_PATH}")"
  MATTERMOST_LOGS_PATH="$(repo_path "${MATTERMOST_LOGS_PATH}")"
  MATTERMOST_PLUGINS_PATH="$(repo_path "${MATTERMOST_PLUGINS_PATH}")"
  MATTERMOST_CLIENT_PLUGINS_PATH="$(repo_path "${MATTERMOST_CLIENT_PLUGINS_PATH}")"
  MATTERMOST_BLEVE_INDEXES_PATH="$(repo_path "${MATTERMOST_BLEVE_INDEXES_PATH}")"

  POSTGRES_IMAGE_REF="postgres:${POSTGRES_IMAGE_TAG}"
  MATTERMOST_IMAGE_REF="mattermost/${MATTERMOST_IMAGE}:${MATTERMOST_IMAGE_TAG}"
}

ensure_dirs() {
  mkdir -p "${GENERATED_DIR}" "${BACKUPS_DIR}"
  mkdir -p \
    "${POSTGRES_DATA_PATH}" \
    "${MATTERMOST_CONFIG_PATH}" \
    "${MATTERMOST_DATA_PATH}" \
    "${MATTERMOST_LOGS_PATH}" \
    "${MATTERMOST_PLUGINS_PATH}" \
    "${MATTERMOST_CLIENT_PLUGINS_PATH}" \
    "${MATTERMOST_BLEVE_INDEXES_PATH}"
}

container_exists() {
  container inspect "$1" | python3 -c 'import json, sys; sys.exit(0 if json.load(sys.stdin) else 1)'
}

container_is_running() {
  container inspect "$1" | python3 -c 'import json, sys; data=json.load(sys.stdin); sys.exit(0 if data and data[0].get("status") == "running" else 1)'
}

network_exists() {
  local network_name="$1"
  container network list --format json | python3 -c 'import json, sys; name=sys.argv[1]; data=json.load(sys.stdin); sys.exit(0 if any(item.get("id") == name for item in data) else 1)' "${network_name}"
}

ensure_network() {
  if network_exists "${NETWORK_NAME}"; then
    return
  fi

  log "creating network ${NETWORK_NAME}"
  container network create "${NETWORK_NAME}"
}

ensure_container_system_running() {
  if container system status >/dev/null 2>&1; then
    return
  fi

  die "Apple container services are not running. Start them with: container system start"
}

write_rendered_env_files() {
  ensure_dirs

  {
    printf 'TZ=%s\n' "${TZ}"
    printf 'POSTGRES_USER=%s\n' "${POSTGRES_USER}"
    printf 'POSTGRES_PASSWORD=%s\n' "${POSTGRES_PASSWORD}"
    printf 'POSTGRES_DB=%s\n' "${POSTGRES_DB}"
  } > "${POSTGRES_ENV_FILE}"

  {
    printf 'TZ=%s\n' "${TZ}"
    while IFS= read -r name; do
      printf '%s=%s\n' "${name}" "${!name}"
    done < <(compgen -A variable MM_ | LC_ALL=C sort)
  } > "${MATTERMOST_ENV_FILE}"
}

image_flags_for_service() {
  case "$1" in
    postgres)
      if [ -n "${POSTGRES_CONTAINER_ARCH}" ]; then
        printf -- '--arch %s ' "${POSTGRES_CONTAINER_ARCH}"
      fi
      if bool_is_true "${POSTGRES_USE_ROSETTA}"; then
        printf -- '--rosetta '
      fi
      ;;
    mattermost)
      if [ -n "${MATTERMOST_CONTAINER_ARCH}" ]; then
        printf -- '--arch %s ' "${MATTERMOST_CONTAINER_ARCH}"
      fi
      if bool_is_true "${MATTERMOST_USE_ROSETTA}"; then
        printf -- '--rosetta '
      fi
      ;;
    *)
      die "unknown service for image flags: $1"
      ;;
  esac
}

remove_container_if_present() {
  local name="$1"
  if container_exists "${name}"; then
    log "deleting container ${name}"
    container delete --force "${name}" >/dev/null
  fi
}

wait_for_postgres() {
  local attempts="${1:-30}"
  local delay="${2:-2}"
  local i

  log "waiting for Postgres readiness"
  for ((i = 1; i <= attempts; i++)); do
    if container exec "${POSTGRES_CONTAINER_NAME}" pg_isready -U "${POSTGRES_USER}" -d "${POSTGRES_DB}" >/dev/null 2>&1; then
      return 0
    fi
    sleep "${delay}"
  done

  return 1
}

wait_for_mattermost() {
  local attempts="${1:-45}"
  local delay="${2:-2}"
  local i
  local url="http://127.0.0.1:${APP_PORT}/api/v4/system/ping"

  log "waiting for Mattermost ping at ${url}"
  for ((i = 1; i <= attempts; i++)); do
    if curl --fail --silent --show-error "${url}" >/dev/null 2>&1; then
      return 0
    fi
    sleep "${delay}"
  done

  return 1
}

start_postgres_container() {
  if container_exists "${POSTGRES_CONTAINER_NAME}"; then
    if container_is_running "${POSTGRES_CONTAINER_NAME}"; then
      log "postgres already running"
      return
    fi

    log "starting existing postgres container"
    container start "${POSTGRES_CONTAINER_NAME}" >/dev/null
    return
  fi

  log "creating postgres container"
  # shellcheck disable=SC2086
  container run \
    --detach \
    --read-only \
    --name "${POSTGRES_CONTAINER_NAME}" \
    --network "${NETWORK_NAME}" \
    --env-file "${POSTGRES_ENV_FILE}" \
    --memory "${POSTGRES_MEMORY}" \
    --tmpfs /tmp \
    --tmpfs /var/run/postgresql \
    --volume "${POSTGRES_DATA_PATH}:/var/lib/postgresql" \
    $(image_flags_for_service postgres) \
    "${POSTGRES_IMAGE_REF}" >/dev/null
}

start_mattermost_container() {
  if container_exists "${MATTERMOST_CONTAINER_NAME}"; then
    if container_is_running "${MATTERMOST_CONTAINER_NAME}"; then
      log "mattermost already running"
      return
    fi

    log "starting existing mattermost container"
    container start "${MATTERMOST_CONTAINER_NAME}" >/dev/null
    return
  fi

  local -a readonly_flags=()
  if bool_is_true "${MATTERMOST_CONTAINER_READONLY:-false}"; then
    readonly_flags+=(--read-only)
  fi

  log "creating mattermost container"
  # shellcheck disable=SC2086
  container run \
    --detach \
    --init \
    "${readonly_flags[@]}" \
    --name "${MATTERMOST_CONTAINER_NAME}" \
    --network "${NETWORK_NAME}" \
    --env-file "${MATTERMOST_ENV_FILE}" \
    --memory "${MATTERMOST_MEMORY}" \
    --tmpfs /tmp \
    --publish "${APP_PORT}:8065/tcp" \
    --publish "${CALLS_PORT}:${CALLS_PORT}/tcp" \
    --publish "${CALLS_PORT}:${CALLS_PORT}/udp" \
    --volume "${MATTERMOST_CONFIG_PATH}:/mattermost/config" \
    --volume "${MATTERMOST_DATA_PATH}:/mattermost/data" \
    --volume "${MATTERMOST_LOGS_PATH}:/mattermost/logs" \
    --volume "${MATTERMOST_PLUGINS_PATH}:/mattermost/plugins" \
    --volume "${MATTERMOST_CLIENT_PLUGINS_PATH}:/mattermost/client/plugins" \
    --volume "${MATTERMOST_BLEVE_INDEXES_PATH}:/mattermost/bleve-indexes" \
    $(image_flags_for_service mattermost) \
    "${MATTERMOST_IMAGE_REF}" >/dev/null
}
