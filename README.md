# Infrastructure

Configuration for self-hosted services, cloud resources, networking, and
operations. Docker Compose stacks are grouped by host; OpenTofu roots
manage the APIs that configure those services and their surrounding
infrastructure.

[![Remote OpenTofu State](https://github.com/jnstockley/infrastructure/actions/workflows/tf-state.yml/badge.svg)](https://github.com/jnstockley/infrastructure/actions/workflows/tf-state.yml)

## Start here

| Area | What you will find |
| --- | --- |
| [Docker](docker/README.md) | Stack layout, shared networks, deployment, and persistence |
| [Photo server](docker/photo-server/README.md) | On-premises applications, identity, photos, and DNS |
| [Racknerd](docker/racknerd/README.md) | Public server applications, VPN, mail, and backups |
| [Synology](docker/synology/README.md) | NAS monitoring agent |
| [OpenTofu](tf/README.md) | Provider roots, remote state, dependencies, and planning |
| [Automation](.github/README.md) | GitHub Actions triggers, deployment behavior, and Renovate |
| [Scripts](scripts/README.md) | Local linting, change detection, SSH, and maintenance helpers |
| [Tests](tests/README.md) | Container image smoke checks and their limits |
| [Security scanning](scanners/README.md) | Repository, host, and local scans |
| [Host services](services/README.md) | Databasus verification agent systemd unit |
| [Operations documentation](docs/README.md) | Runbook index and documentation maintenance rules |

## How the pieces fit

```mermaid
flowchart TD
    Repo[Git repository] --> Actions[GitHub Actions]
    Repo --> Compose[Docker Compose stacks]
    Repo --> Tofu[OpenTofu provider roots]
    Secrets[Infisical secrets] --> Actions
    Actions --> Deploy[Arcane GitOps]
    Deploy --> Photo[Photo server]
    Deploy --> Rack[Racknerd]
    Compose --> Photo
    Compose --> Rack
    Compose --> NAS[Synology: manual deployment]
    Tofu --> State[GitLab HTTP state]
    Tofu --> APIs[Service and infrastructure APIs]
    Actions --> Scans[Lint, smoke checks, and security scans]
```

The diagram separates stored configuration from automation. A checked-in
stack or resource is a desired configuration, not proof that it is running.
See the area documentation for workflow coverage and manual prerequisites.

## Working locally

Use Python 3.14 with `uv`; install the tools required by
[scripts/lint.sh](scripts/lint.sh) separately. The lint suite includes YAML,
Compose, shell, Python, and OpenTofu formatting checks.

```bash
uv sync
bash scripts/lint.sh
```

For a Compose change, supply the stack's host-local environment first:

```bash
docker compose -f docker/photo-server/immich/compose.yml config --quiet
FILES=docker/photo-server/immich/compose.yml uv run pytest tests/test_containers.py
```

The pytest command needs a Docker daemon and checks a selected image's
startup; it does not validate the full application. See
[the testing guide](tests/README.md). For infrastructure changes, use the
[OpenTofu workflow](tf/README.md) and review the plan before applying.

## Documentation

Keep READMEs and runbooks focused on general operating guidance. Update
Markdown when those instructions become inaccurate or a new major area
needs an overview; routine configuration edits do not require a prose
update. Keep change summaries and validation results in commits or PRs.
See [AGENTS.md](AGENTS.md) and the
[documentation guide](docs/documentation.md) for scope and conventions.

Store secret values in the approved secret store or host-local environment
files. Document variable names and provisioning steps, never credentials.

## Existing follow-ups

- Complete the migration to Infisical on hosts.
- Update the Databasus healthcheck as needed.
- Finish Arcane agent setup.
- Configure SimpleLogin OIDC login with Authentik.

These are carried forward from the previous README; configuration in this
repository does not establish whether the operational work is complete.
