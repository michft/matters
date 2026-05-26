# PLAN

## Goal

Build a repo-managed Apple Containers deployment that reaches the same practical end-state as the Mattermost Docker deployment from:

- `docker-compose.yml`
- `docker-compose.without-nginx.yml`
- `env.example`

For this plan, "same end-state" means:

- One Postgres service for Mattermost.
- One Mattermost service with the same persistent data/config/plugin/index mounts.
- Mattermost exposed directly on the host without NGINX.
- Calls port exposed on TCP and UDP.
- Environment-driven configuration shaped like the upstream Docker setup.

HTTPS is explicitly deferred.

## Scope

In scope:

- Single-machine deployment on macOS using Apple's `container` CLI.
- Repo-local scripts/config to stand up, tear down, inspect, and upgrade the stack.
- Persistent storage layout that mirrors the upstream Mattermost Docker repo.
- A local developer/operator workflow that feels similar to `docker compose up -d`.

Out of scope for now:

- HTTPS, certificates, Let's Encrypt, reverse proxying.
- Kubernetes, HA, clustering, external object storage, external search, external DB.
- A Linux production deployment target.
- Watchtower-style auto-updates.

## Constraints And Assumptions

- Host must be Apple silicon.
- Host should be on macOS 26, because Apple `container` networking is materially better there.
- Apple `container` is a container runtime, not a Compose replacement.
- Each container runs in its own lightweight VM, so memory sizing matters more than in a shared-VM Docker Desktop setup.
- Upstream Mattermost configuration will be used as the source of truth for env names and volume layout where practical.

## Target Topology

The initial topology should match the upstream "without nginx" deployment:

- `postgres`
  - image: `postgres:${POSTGRES_IMAGE_TAG}`
  - private to the container network
  - persistent data mount

- `mattermost`
  - image: `mattermost/${MATTERMOST_IMAGE}:${MATTERMOST_IMAGE_TAG}`
  - depends on Postgres being reachable
  - persistent mounts for:
    - config
    - data
    - logs
    - server plugins
    - webapp plugins
    - Bleve indexes
  - host-published ports:
    - `${APP_PORT}:8065/tcp`
    - `${CALLS_PORT}:${CALLS_PORT}/tcp`
    - `${CALLS_PORT}:${CALLS_PORT}/udp`

## Important Parity Decisions

### 1. Use the non-NGINX upstream shape first

The best parity target for phase 1 is the upstream combination of:

- base `docker-compose.yml`
- `docker-compose.without-nginx.yml`

That avoids mixing two changes at once:

- moving from Docker Compose to Apple Containers
- removing TLS termination

### 2. Keep the upstream volume layout

Use repo-local directories that mirror upstream paths:

- `volumes/db/var/lib/postgresql/data`
- `volumes/app/mattermost/config`
- `volumes/app/mattermost/data`
- `volumes/app/mattermost/logs`
- `volumes/app/mattermost/plugins`
- `volumes/app/mattermost/client/plugins`
- `volumes/app/mattermost/bleve-indexes`

This keeps upgrades, backup instructions, and operator expectations close to the Mattermost Docker repo.

### 3. Mirror the upstream env model

Create a local env file shaped like the upstream `env.example`, then reduce only what is HTTPS-specific.

Keep:

- `POSTGRES_*`
- `MATTERMOST_IMAGE`
- `MATTERMOST_IMAGE_TAG`
- `APP_PORT`
- `CALLS_PORT`
- all `MATTERMOST_*_PATH`
- `MM_SQLSETTINGS_DRIVERNAME`
- `MM_SQLSETTINGS_DATASOURCE`
- `MM_BLEVESETTINGS_INDEXDIR`

Adjust:

- `MM_SERVICESETTINGS_SITEURL`
  - use `http://...` for phase 1
  - include `:${APP_PORT}` unless fronted later by a reverse proxy on 80/443

Drop for now:

- NGINX image/config/cert variables
- HTTPS/HTTP proxy port variables only used by NGINX

## Apple Containers Gap Analysis

Apple `container` gives us the low-level primitives we need:

- image pull/build/run
- env files
- bind mounts and named volumes
- user-defined networks
- published TCP/UDP ports
- memory limits

But it does not give us Compose-level orchestration out of the box. The main missing behaviors we need to replace are:

- `depends_on`
- restart policy parity with `unless-stopped`
- one-command multi-service bring-up
- compose-style config rendering
- health/wait sequencing

So the repo should provide a thin orchestration layer with shell scripts rather than trying to force raw `container run` commands into manual use.

## Repository Deliverables

Phase 1 should create:

- `env.example`
- `.env.local` format documentation
- `scripts/check-prereqs.sh`
- `scripts/init-host.sh`
- `scripts/up.sh`
- `scripts/down.sh`
- `scripts/restart.sh`
- `scripts/logs.sh`
- `scripts/status.sh`
- `scripts/upgrade.sh`
- `scripts/backup.sh`
- `scripts/restore.sh`

Optional but likely useful:

- `scripts/reset-dev.sh`
- `scripts/render-env.sh`

## Planned Runtime Model

### Host bootstrap

`scripts/init-host.sh` should:

- verify `container` is installed
- verify `container system start` has been run
- create the repo-local volume directories
- create a user-defined network such as `mattermost`
- optionally pre-pull the configured images

### Database container

Create or run a `postgres` container with:

- `--name postgres`
- `--network mattermost`
- `--env-file .env.local`
- `--volume <repo>/volumes/db/var/lib/postgresql/data:/var/lib/postgresql`
- `--tmpfs /tmp`
- `--tmpfs /var/run/postgresql`
- `--memory 16G`

Note:

- The upstream Docker file mounts the data path under `/var/lib/postgresql`, not only the nested `data` directory. Match that exactly unless testing proves otherwise.

### Mattermost container

Create or run a `mattermost` container with:

- `--name mattermost`
- `--network mattermost`
- `--env-file .env.local`
- bind mounts for all Mattermost state directories
- `--publish ${APP_PORT}:8065`
- `--publish ${CALLS_PORT}:${CALLS_PORT}/tcp`
- `--publish ${CALLS_PORT}:${CALLS_PORT}/udp`
- `--memory 4G`
- `--tmpfs /tmp`
- `--read-only` only if later validated

Use `--init` for Mattermost unless testing shows the image already handles PID 1 cleanly enough.

## Sequencing Strategy

Because there is no Compose `depends_on`, `scripts/up.sh` should do explicit orchestration:

1. Ensure the Apple `container` system is running.
2. Ensure the `mattermost` network exists.
3. Create required host directories.
4. Start `postgres`.
5. Wait for Postgres readiness.
6. Start `mattermost`.
7. Poll `http://localhost:${APP_PORT}/api/v4/system/ping` until healthy.

Postgres readiness can be implemented in one of two ways:

- preferred: `container exec postgres pg_isready`
- fallback: TCP probe from a short-lived helper container or from the host

## Networking Strategy

Primary plan:

- Put both containers on one user-defined network named `mattermost`.
- Do not publish Postgres to the host.
- Publish only the Mattermost application and calls ports.

Open question to validate in the first spike:

- whether container-name DNS on the Apple `container` network is reliable enough to use `postgres` directly in `MM_SQLSETTINGS_DATASOURCE`

Fallback if name-based service discovery is not sufficient:

- inspect the `postgres` container IP during `up.sh`
- render `MM_SQLSETTINGS_DATASOURCE` dynamically before starting Mattermost

## Restart And Persistence Strategy

Phase 1:

- Treat this as an operator-managed stack.
- `scripts/up.sh` recreates missing containers and starts stopped ones.
- `scripts/down.sh` stops containers without deleting data.

Phase 2:

- Add `launchd` wrappers if we need "start on login/boot" or restart behavior closer to `unless-stopped`.

I would not mix `launchd` into the first implementation. The runtime parity work is more important first.

## Upgrade Strategy

The upgrade workflow should mirror the Docker repo's image-tag-driven model:

1. Change image tags in `.env.local`.
2. Pull new images.
3. Stop Mattermost.
4. Recreate the Mattermost container with the same mounts/env.
5. Run DB migrations via normal Mattermost startup.
6. Verify `/api/v4/system/ping`.

Postgres upgrades should be treated as a separate, explicit workflow, not silently bundled into app upgrades.

## Validation Criteria

The plan is complete when the repo can reliably produce this outcome:

- `container ls` shows running `postgres` and `mattermost`
- Mattermost is reachable at `http://localhost:${APP_PORT}`
- `GET /api/v4/system/ping` succeeds
- data survives container stop/start
- uploaded files, installed plugins, and Bleve indexes survive restart
- calls port is published on both TCP and UDP

## Implementation Phases

### Phase 0: Reality checks

- Confirm the official Mattermost image works under Apple `container`.
- Confirm the image architecture story:
  - native `arm64`, or
  - `amd64` with `--arch amd64 --rosetta`
- Confirm Postgres and Mattermost can communicate on a user-defined Apple `container` network.

### Phase 1: Minimal parity

- Add env file template.
- Add host directory bootstrap.
- Add network bootstrap.
- Add `up/down/logs/status`.
- Boot the stack without HTTPS.

### Phase 2: Operational hardening

- Add readiness checks and clearer failures.
- Add backup/restore scripts.
- Add upgrade workflow.
- Decide whether launchd-based restart automation is needed.

### Phase 3: HTTPS later

- Introduce reverse proxying.
- Move `MM_SERVICESETTINGS_SITEURL` from `http://...:${APP_PORT}` to the final HTTPS URL.
- Add certificate management.

## Risks

- Mattermost image architecture may require Rosetta-backed `amd64` execution.
- Apple `container` networking behavior differs from Docker enough that service discovery may need a workaround.
- The upstream Docker `restart` behavior does not map directly to Apple `container`.
- Memory behavior is different because each container is its own lightweight VM.
- The Mattermost calls port may need extra validation in Apple `container`, since we need both TCP and UDP parity.

## Recommended First Build Slice

Build the smallest vertical slice first:

1. `init-host.sh`
2. `up.sh` for `postgres`
3. Postgres readiness probe
4. `up.sh` for `mattermost`
5. host ping check on `/api/v4/system/ping`

That proves the critical runtime parity before spending time on boot automation, backups, or HTTPS.
