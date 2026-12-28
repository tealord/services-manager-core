---
name: new-service-template
description: Create a new service template for the services-manager (services-manager-core) and register it in services.yaml. Use when the user wants to add, create, register or set up a new service or a new service template, e.g. "add a service for X", "new template for Y", "deploy Z with the services manager".
---

# New service template

Creates `templates/<name>/docker-compose.yml` plus the `services.yaml` entry, validates both, and hands the remaining commands to the user.

**Limits:** never run `deploy`, `start`, `release`, `restart`, `infisical-set` or anything else that reaches a remote host. Never read, print or change `.env`. Do not change existing templates unless the user agrees.

All paths are relative to the project root (the directory that contains `services-manager-core/` and `services.yaml`).

## Workflow

1. **Clarify requirements** before creating files. Ask for whatever is missing:
   - ready-made image (name and tag) or own build with a `Dockerfile`?
   - is it a web service reachable via a domain? If yes: internal HTTP port of the container. If no: no Traefik labels and no reverse proxy network
   - service name (FQDN, the key in `services.yaml`) and target host
   - extra services (database, cache) and volumes
   - environment variables, and which of them are secrets
2. **Check for a name conflict.** If `services-manager-core/templates/<name>` exists, ask explicitly: a project template with the same name overrides the core template (`resolve_template_dir`).
3. **Create the template** in `templates/<name>/`, never inside the submodule. Exception: the user says explicitly that it should become a general core template.
4. **Add the entry to `services.yaml`** (`template`, `host`, `env`, `networks`, optionally `image`, `version`).
5. **Validate** and fix until it passes. `render` only prints the compose file locally; it contacts neither the host nor Infisical:
   ```bash
   ./services.sh -s <service> render
   ```
   Check the output against the conventions below. If Docker is available locally, also run:
   ```bash
   ./services.sh -s <service> render | docker compose -f - config
   ```
   Runtime variables are not set locally, so warnings about unset variables are expected.
6. **Hand over to the user**, who runs these steps themselves:
   - one `./services.sh -s <service> infisical-set <KEY> <value>` per secret, never with a real value. For secrets the user generates, put the generating command in place of the value, e.g. `infisical-set AUTH_SECRET "$(openssl rand -hex 32)"`; for secrets from a third party use a placeholder and say where the value comes from
   - if a new network was added to the reverse proxy: `./services.sh -s <rp-service> release`
   - own build: `build`, `push`; then always `release` (`deploy` and `start` in one step)

## Template conventions

Start from an existing core template and change only what differs:

- `services-manager-core/templates/uptime-kuma/docker-compose.yml`: simple web service
- `services-manager-core/templates/nextcloud/docker-compose.yml`: web service with database, named volume and secrets. Do not copy its `image:` line; for own builds use `${IMAGE}:${VERSION}` as described below.

**Placeholders.** `render_compose` substitutes only `${NAME}`, `${SERVICE}`, `${IMAGE}`, `${VERSION}`, `${NETWORKS}` and `${NETWORK_DEFINITIONS}`. `NAME` is the service name with dots replaced by dashes, `SERVICE` the FQDN. Every other `${VAR}` stays in the rendered compose and is resolved by Docker Compose at runtime from the `env:` of the service in `services.yaml` (scalar values and `from: infisical`).

**Reserved names.** These six names must not be used as keys under `env:` in `services.yaml` (`protect_reserved_env_vars`).

**Indentation.** `${NETWORKS}` stands alone on its line under `services.<svc>.networks:` with exactly 6 spaces. `${NETWORK_DEFINITIONS}` stands alone under the top-level `networks:` with exactly 2 spaces. The generators emit their continuation lines at exactly these columns.

**Skeleton.**
- `name: ${NAME}`; the main service is called `${NAME}` with `container_name: ${NAME}`
- side services are `${NAME}_db`, `${NAME}_redis`, ... with the same `container_name`
- `restart: unless-stopped`
- named volumes carry the `${NAME}_` prefix; otherwise relative bind mounts (`./data`), which end up in `/opt/docker/<service>/` on the host
- no `ports:` for web services, routing goes through Traefik

**Traefik labels.** Only for web services. Copy the label block from `uptime-kuma` unchanged and adjust only `loadbalancer.server.port`. It defines router `${NAME}` (entrypoint `websecure`, ``Host(`${SERVICE}`)``, `tls.certresolver=le`), router `${NAME}-redirect` (entrypoint `web`, middleware `redirect-to-https`) and the `redirect-to-https` middleware itself.

**Secret comments.** Put a comment directly above every line that takes a secret, saying how to obtain the value:
- generated secrets: the exact command, e.g. `# generate: openssl rand -hex 32`. Look up the format the application requires (length, character set, encoding, key type) in its documentation and do not guess. Without documented requirements use `openssl rand -hex 32`; hex is safe inside connection URLs, base64 (`+`, `/`, `=`) is not
- third-party secrets (API keys, SMTP passwords, OAuth client secrets): where the value comes from
- secrets that must never change after the first start (encryption keys): say so in the comment

If a secret is used by several services, comment its first occurrence. Never generate or print a secret value yourself.

**Own build.** If the template contains a `Dockerfile`, reference the image as

```yaml
    image: ${IMAGE}:${VERSION}
```

`IMAGE` is `image:` from `services.yaml` and defaults to the template name; `VERSION` is `version:` and defaults to `latest`. On `deploy` the host pulls `$DOCKER_URL/$IMAGE:$VERSION` from the registry in `.env` and re-tags it as `$IMAGE:$VERSION`. Note that `build` and `push` only produce and publish `<template>:latest`. With a `version:` other than `latest` or a custom `image:`, tell the user that this tag has to reach the registry by other means (CI or a manual `docker tag` and `docker push`).

## services.yaml conventions

```yaml
services:
  app.example.com:
    template: my-app
    host: node1.example.com
    env:
      POSTGRES_DB: app
      POSTGRES_USER: app
      POSTGRES_PASSWORD:
        from: infisical
    networks:
      - app-example-com_net
```

**Secrets** never appear in plain text. Use `KEY: { from: infisical }` or the block form above. Every such key must exist in Infisical before any command other than `render` and `infisical-*` works, so list the `infisical-set` commands first in the handover.

**Networks.** Look up the name of the reverse proxy network in the existing reverse proxy entry of `services.yaml`.
- Simple service: only the reverse proxy network, e.g. `rp-node1-example-com_net`.
- Service with internal services (database, cache): its own network `<service-name-with-dashes>_net`, e.g. `app-example-com_net` for `app.example.com`. Add this network to the `networks:` of the reverse proxy entry as well, otherwise Traefik cannot reach the container.
