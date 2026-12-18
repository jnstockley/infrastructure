# Repository automation

[Repository overview](../README.md)

GitHub Actions validates configuration, plans/applies OpenTofu roots,
deploys selected Compose projects, and uploads security scan results.
Workflow YAML is the source of truth for exact actions, permissions,
environments, and credentials.

## Workflow map

| Workflow | Trigger | Behavior |
| --- | --- | --- |
| [Lint](workflows/lint.yml) | PRs to `main`/`beta`; pushes to `main` | Detects changed file types and runs relevant linters, including Markdown |
| [Docker compatibility](workflows/docker-compatibility.yml) | PRs to `main` or `beta` | Reports a check on every PR and smoke-tests changed images in Compose files |
| [Legacy Docker deploy](workflows/deploy.yml) | Closed PRs to `main` matching those hosts' `compose.yml` | Finds changed stacks and recreates them over SSH |
| [Remote OpenTofu State](workflows/tf-state.yml) | PRs to `main` or `beta`; pushes to eligible paths on `main` | Reports a check on every PR and validates affected provider roots |
| [Trivy repository](workflows/trivy-scan.yml) | PRs/pushes to `main`, daily 06:17 UTC, or manual dispatch | Scans misconfigurations, secrets, and dependency files |
| [Trivy hosts](workflows/trivy-host-scan.yml) | Daily 07:23 UTC or manual dispatch on `main` | Scans installed Debian packages on Racknerd and the photo server |

The lint workflow retains a `nix/**` filter and Nix lint job, although this
checkout has no `nix/` directory. Local [lint.sh](../scripts/lint.sh) does
not run Markdown lint or Nix checks; Markdown has a separate CI job.

## Compose delivery flow

```mermaid
flowchart TD
    Compose[PR to main or beta with a changed Compose image] --> Smoke[Image startup smoke check]
    Review[PR to main] --> Lint[Changed-type lint and security scans]
    Main[Push to main] --> Tofu[Reconcile Arcane Git Syncs over WireGuard]
    Main --> Arcane[Arcane polls main every five minutes]
```

The [Arcane deployment guide](../tf/arcane/README.md) covers the transition
from the legacy SSH workflow. Synology is outside this deployment flow.

## OpenTofu execution

Provider jobs use Infisical's `open-tofu` project with matching GitHub and
Infisical environment names. Each root configures an HTTP state backend,
validates, and writes a saved plan. Apply is conditional on a `push` event
to `refs/heads/main`. Concurrency groups serialize each provider root;
there is no cross-root dependency ordering.

The [OpenTofu overview](../tf/README.md) maps remote-state dependencies and
the Cloudflare/Authentik cycle. The Tailscale path filter currently uses
`tf/tailcale/**`, and Databasus has no provider job. Provider README changes
can select an existing root's job because filters cover whole directories.
CI uses WireGuard for Arcane, Proxmox, UniFi, and Uptime Kuma private API
access. Arcane plans against its state on PRs and pushes. A push to
`main` applies the plan. Existing projects are adopted locally during
cutover. See the
[Arcane guide](../tf/arcane/README.md).

## Security reports and dependency updates

See [the scanning guide](../trivy/README.md) for scanner scope, host
connection settings, and GitHub alert reconciliation.

[Renovate configuration](renovate.json) targets `main` and waits seven days
before opening or updating dependency PRs, with a three-day cooldown for
Docker images.
Updates without a usable release timestamp stay pending. This can include
images from GitHub Container Registry and weekly lockfile maintenance.
Renovate's advisory-driven security updates can bypass the cooldown.

Renovate pins Docker images by digest and GitHub Actions by full commit SHA.
Eligible Docker patch and digest updates and SHA-pinned GitHub Actions minor
and patch releases merge after checks pass. Initial GitHub Actions pins,
same-tag SHA changes, and major releases go through manual review.
Renovate includes a custom manager for `.opentofu-version`.
It also retains Nix rules for a tree that is currently absent. Dependency
PRs still require documentation review when behavior or prerequisites
change; see [the maintenance policy](../docs/documentation.md).

## Required checks on main

The [required checks ruleset](rulesets/main-required-checks.json) requires
Lint, Docker Compatibility, OpenTofu, and the three Trivy scans. Lint,
Docker Compatibility, and OpenTofu each report a summary check. Jobs that
do not apply to the changed paths show as skipped. The summary succeeds
when change detection succeeds and applicable jobs pass.

Merge the workflow changes into `main` before importing the active ruleset
under **Settings → Rulesets → New ruleset → Import a ruleset**. The ruleset
requires PR branches to be up to date with `main`.

## Changing automation

Keep triggers, path filters, job conditions, environment names, OIDC
subjects, required permissions, and remote commands aligned. Review
[Infisical identity resources](../tf/infisical/README.md) when adding a
job environment. Validate changed shell/YAML and describe which event and
path combination exercises the intended job.

**Maintenance:** update this workflow map, flow diagram, and affected area
guides with every automation change. Follow
[the required checklist](../docs/documentation.md).
