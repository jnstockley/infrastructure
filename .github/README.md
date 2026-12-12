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
| [Docker compatibility](workflows/docker-compatibility.yml) | PRs to `beta` changing Racknerd/photo server `compose.yml` | Selects changed files, installs Python dependencies, and runs image smoke checks |
| [Legacy Docker deploy](workflows/deploy.yml) | Closed PRs to `main` matching those hosts' `compose.yml` | Finds changed stacks and recreates them over SSH |
| [Remote OpenTofu State](workflows/tf-state.yml) | PRs and pushes touching OpenTofu or eligible Docker paths | Validates and reconciles provider roots, including Arcane |
| [Trivy repository/images](workflows/trivy-scan.yml) | PRs/pushes to `main`, Monday 06:00 UTC, or manual dispatch | Repository filesystem, IaC, and conditionally Docker image scans |
| [Trivy hosts](workflows/trivy-host-scan.yml) | Monday 07:00 UTC or manual dispatch | Runs host filesystem scans on Racknerd and photo server and retrieves SARIF |

The lint workflow retains a `nix/**` filter and Nix lint job, although this
checkout has no `nix/` directory. Local [lint.sh](../scripts/lint.sh) does
not run Markdown lint or Nix checks; Markdown has a separate CI job.

## Compose delivery flow

```mermaid
flowchart TD
    Beta[PR to beta with matching Compose change] --> Smoke[Image startup smoke check]
    Review[PR to main] --> Lint[Changed-type lint and security scans]
    Main[Push to main] --> Tofu[Reconcile Arcane Git Syncs over WireGuard]
    Tofu --> Arcane[Trigger Arcane Git Sync for changed stacks]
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

See [the scanning guide](../trivy/README.md) for scan scope, exclusions,
image filtering, and report limitations. The image job runs when Docker
paths change or on scheduled/manual runs. It extracts static image strings
across `docker/`, scans unique references, and combines SARIF reports.

[Renovate configuration](renovate.json) targets `beta`, enables weekly
lockfile maintenance, and includes a custom manager for `.opentofu-version`.
It also retains Nix rules for a tree that is currently absent. Dependency
PRs still require documentation review when behavior or prerequisites
change; see [the maintenance policy](../docs/documentation.md).

## Changing automation

Keep triggers, path filters, job conditions, environment names, OIDC
subjects, required permissions, and remote commands aligned. Review
[Infisical identity resources](../tf/infisical/README.md) when adding a
job environment. Validate changed shell/YAML and describe which event and
path combination exercises the intended job.

**Maintenance:** update this workflow map, flow diagram, and affected area
guides with every automation change. Follow
[the required checklist](../docs/documentation.md).
