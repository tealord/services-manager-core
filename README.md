# Service Manager Core

## What is this?

This repository provides a **lightweight service management framework** for building, publishing, and operating Docker-based services in a **reproducible and revision-safe way**.

It is designed to simplify the full lifecycle of services:

* building Docker images locally (including multi-arch)
* publishing images to a central Docker registry
* deploying and operating services on remote servers
* documenting all running services declaratively and version-controlled

The Service Manager abstracts this process so services can be built and deployed **consistently and repeatably**, independent of local architecture.

---

## Core concept

This repository is the **core module** and is intended to be used as a **Git submodule** inside a company- or project-specific services repository.

It provides:

* reusable service templates
* build & deploy scripts
* [Infisical](https://infisical.com) integration for centralized secure handling of secrets
* [Docker Registry](https://docs.docker.com/registry/) integration for authenticated image build, push, and pull operations
* instruction on how to build your own services manager

---

## Using this module (recommended setup)

Create a new repository for a specific company or project and clone it:

```bash
git clone git@github.com:example-org/example-services.git
cd example-services
```

### Add the Service Manager Core as a submodule

```bash
git submodule add git@github.com:tealord/services-manager-core.git
bash ./services-manager-core/scaffold/install.sh
```

### Server side setup

> TODO: Complete the server-side setup documentation. All services are deployed under `/opt/docker`.

### Deploy and configure Reverse Proxy

The reverse proxy provides HTTPS/SSL termination and routing for all HTTP services.

#### 1. Add the reverse proxy to `services.yaml`

```yaml
services:
  rp.node1.example.com:
    template: reverse-proxy
    host: node1.example.com
    env:
      ACME_EMAIL: admin@example.com
    networks:
      - rp-node1-example-com_net
```

`ACME_EMAIL` is required: it is the contact address used for the Let's Encrypt (ACME) registration.

#### 2. Deploy and start the reverse proxy

```bash
./services.sh -s rp.node1.example.com deploy
./services.sh -s rp.node1.example.com start
```

#### 3. Network configuration

There are two common cases for service networking:

**A) Simple service (no dedicated network needed)**

If a service only needs to be reachable via the reverse proxy and has no other network dependencies, you can attach it directly to the reverse proxy network:

```yaml
services:
  app.example.com:
    template: my-app
    host: node1.example.com
    networks:
      - rp-node1-example-com_net
```

**B) Complex service (dedicated network required)**

If a service has its own internal network (e.g. database, cache, private backends), you must:

1. Add the service network to the service itself
2. Also attach that network to the reverse proxy service so it can reach the container

Example:

```yaml
services:
  rp.node1.example.com:
    template: reverse-proxy
    host: node1.example.com
    networks:
      - rp-node1-example-com_net
      - app-example-com_net

  app.example.com:
    template: my-app
    host: node1.example.com
    networks:
      - app-example-com_net
```

This ensures Traefik (reverse proxy) can route to services across the correct Docker networks.

### Deploy and configure Infisical

Infisical is used as the centralized secrets manager for all services.

#### 1. Generate initial ENCRYPTION_KEY and AUTH_SECRET

Infisical requires a persistent encryption key to protect all stored secrets.

```bash
# ENCRYPTION_KEY
openssl rand -hex 16
# AUTH_SECRET
openssl rand -base64 32
```

**Important**

* This key is a **root secret**
* It must **not** be committed to Git
* It must be **stored securely outside of this repository** (password manager, secure notes, etc.)

---

#### 2. Initial bootstrap

For the initial bootstrap, the encryption key is temporarily defined in `services.yaml`

```yaml
services:
  infisical.example.com:
    template: infisical
    host: node1.example.com
    env:
      ENCRYPTION_KEY: <generated-encryption-key>
      AUTH_SECRET: <generated-auth-secret>
      POSTGRES_PASSWORD: <password>
    networks:
      - infisical-example-com_net
```

Deploy Infisical:

```bash
./services.sh -s infisical.example.com deploy
./services.sh -s infisical.example.com start
```

**Important:** after Infisical is up, add its network to the reverse proxy service (as described above), then redeploy/restart the reverse proxy so it can route to Infisical over that network:

```bash
./services.sh -s rp.node1.example.com deploy
./services.sh -s rp.node1.example.com restart
```

## Infisical: UI setup + credentials for this repo

After deploying Infisical and logging into the UI, configure it so this repo can authenticate via Universal Auth.

### 1) Disable public signups

For production deployments, disable user self-signups:

- Open the admin UI at `https://infisical.example.com/admin`
- In **General settings**, disable **Allow user signups**

### 2) Create a project and copy the Project ID

Create (or select) the project that will store your secrets:

- **Organization** → **Overview** → **Add new Project**
- Go to **Project** → **Settings** → **General**
- Copy the **Project ID**
- Store it in your local `.env` as `INFISICAL_WORKSPACE_ID`

### 3) Create a Machine Identity (Universal Auth)

Create an organization-level machine identity for automated access (example name: `services-manager`):

- **Organization** → **Access Control** → **Machine Identities**
- **Create Organization Machine Identity**
- In the created identity, open **Universal Auth**
- Copy the **Client ID**
- Create a **Client Secret** and copy it

### 4) Grant the Machine Identity access to the project

Add the Machine Identity to your Infisical project with sufficient permissions (typically **Admin** for initial setup).

### 5) Configure this repo via `.env`

Add the following variables to your local `.env` (do not commit this file):

```bash
INFISICAL_URL=https://infisical.example.com
INFISICAL_CLIENT_ID=xxx
INFISICAL_CLIENT_SECRET=xxx
INFISICAL_WORKSPACE_ID=xxx
```

---

#### 3. Store the secret env in Infisical

Once Infisical is running:

```bash
./services.sh -s infisical.example.com infisical-set ENCRYPTION_KEY xxx
./services.sh -s infisical.example.com infisical-set AUTH_SECRET xxx
./services.sh -s infisical.example.com infisical-set POSTGRES_PASSWORD xxx
```

From this point on, Infisical can provide the secret env during deployments.

---

#### 4. Switch to Infisical-managed secret

Remove the encryption key from `services.yaml` and replace it with a reference:

```yaml
services:
  infisical.example.com:
    template: infisical
    host: node1.example.com
    env:
      ENCRYPTION_KEY:
        from: infisical
      AUTH_SECRET:
        from: infisical
      POSTGRES_PASSWORD:
        from: infisical
    networks:
      - infisical-example-com_net
```

Redeploy Infisical:

```bash
./services.sh -s infisical.example.com deploy
./services.sh -s infisical.example.com restart
```

---

#### 5. Critical notes

* The encryption key **must be backed up externally**
* Losing the key means **all Infisical data becomes unrecoverable**
* The key **must never be regenerated**
* This bootstrap approach avoids special-case logic in the deployment code

### Deploy and configure Docker Registry

If your services repository contains **custom builds** (i.e. you build images locally and deploy them to remote hosts), you need a **Docker registry** so the remote host can pull the exact image version you built.

This repository ships a ready-to-use registry template (`docker-registry`).

#### 1. Add the registry service to `services.yaml`

Example:

```yaml
services:
  # DOCKER REGISTRY
  docker.example.com:
    template: docker-registry
    host: node1.example.com
    networks:
      - rp-node1-example-com_net
```

#### 2. Deploy and start the registry

```bash
./services.sh -s docker.example.com deploy
./services.sh -s docker.example.com start
```

#### 3. Configure registry credentials (htpasswd)

The registry uses basic auth via an `htpasswd` file on the target host.

On your machine, generate an entry (replace `docker` with your desired username):

```bash
htpasswd -Bn docker
```

Copy the output into the `htpasswd` file on the target host:

- Path: `/opt/docker/docker.example.com/auth/htpasswd`

#### 4. Configure this repo to use the registry

Add the registry access details to your local `.env` (do not commit):

```bash
# DOCKER REGISTRY
DOCKER_URL=docker.example.com
DOCKER_USER=docker
DOCKER_PASS=your-password
```

These variables are used by the `login`/`logout` flow during `push` and during remote `deploy` when a template contains a `Dockerfile`.

#### 5. (Optional) Store registry credentials in Infisical

If you want an additional layer of safety and documentation, you can also store the credentials in Infisical.

Important: This **does not replace** the local `.env` values. The Service Manager still relies on `DOCKER_URL`, `DOCKER_USER`, and `DOCKER_PASS` from `.env` for registry login/push/pull.

```bash
./services.sh -s docker.example.com infisical-set DOCKER_USER docker
./services.sh -s docker.example.com infisical-set DOCKER_PASS your-password
```

---

## Recommended structure for your services repository

```
example-services/
├── services-manager-core/   # git submodule (this repo)
├── templates/               # your custom templates
├── services.yaml            # service deployment definition
├── .env                     # infisical access tokens (NOT committed)
├── .gitignore
└── README.md
```

---

## Service definitions

All services are declared in a single `services.yaml` file.

This file:

* is fully version-controlled
* documents **what runs in production**
* contains **no secrets**, only references resolved by Infisical

Example (simplified):

```yaml
services:
  app.example.com:
    template: laravel-app
    host: node1.example.com
    version: v1.2.0
    env:
      DB_PASSWORD: ${DB_PASSWORD}
```

---

## Templates

Project- or company-specific templates can be added in:

```
templates/
```

### Claude skill: `new-service-template`

The core ships a [Claude Code](https://claude.com/claude-code) skill that creates new service templates according to the conventions of this framework, adds the `services.yaml` entry and validates the result with `./services.sh -s <service> render`. It never deploys and never sets secrets.

* Location: `services-manager-core/.claude/skills/new-service-template/`
* `scaffold/install.sh` links it to `.claude/skills/new-service-template` in the project
* Existing projects: do not re-run `install.sh` (it overwrites `services.yaml` and `.env`). If `.claude/skills/new-service-template` is missing in the project, run this from the project root instead:

```bash
bash ./services-manager-core/scaffold/link-skills.sh
```

`link-skills.sh` links every skill of the core, can be run at any time, and never overwrites skills or links that already exist. Run it again after updating the core to pick up new skills.

---

## Building and publishing images

The Service Manager supports:

* native local builds
* multi-architecture builds (e.g. `linux/amd64`, `linux/arm64`)
* publishing images to your private registry

---

## Example Usage (Build and Deployment)

Typical flow:

1. resolve templates
2. fetch secrets from the secrets manager
3. build or pull Docker images
4. deploy services on the target host

```
./services.sh -s app.example.com build
./services.sh -s app.example.com push
./services.sh -s app.example.com release
```

`release` runs `deploy` and then `start`, and stops if the deploy fails. The two steps are also available on their own:

* `deploy` writes the compose file to the host, pulls the image and creates missing networks. Running containers are not touched
* `start` runs `docker compose up -d`, which recreates only containers whose image or configuration (including secrets) changed
* `restart` stops all containers of the service first, including databases. It is only needed when nothing changed but the service should start again

To inspect what `deploy` would write to the host, print the rendered `docker-compose.yml` locally. `render` contacts neither the target host nor Infisical:

```
./services.sh -s app.example.com render
./services.sh -s app.example.com render | docker compose -f - config
```

---

## Requirements

* `docker`, `docker compose`
* `ssh` access to target hosts
* [`yq`](https://github.com/mikefarah/yq)
* `envsubst` (from `gettext`)
