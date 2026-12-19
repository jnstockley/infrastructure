# Trivy scanning

[Security scanners](../README.md) · [Repository workflow](../../.github/workflows/trivy-scan.yml)

GitHub Actions publishes Trivy results for `main` under **Security and quality
→ Code scanning**. Pull requests to `main` also publish misconfiguration and
secret results to GitHub Code scanning. Those two scans report all severities
and fail the workflow check if there are findings.
Host and dependency vulnerability scans report HIGH and CRITICAL findings
with an available fix.

To run a scan manually, open **Actions → Trivy Security Scanning → Run
workflow** and select an individual repository scan or `all`. Use
**Trivy Linux Host Scanning → Run workflow** on `main` to scan all hosts.

| Scan | Configuration | Alert identity |
| --- | --- | --- |
| Repository misconfigurations | [repository-misconfig.yaml](repository-misconfig.yaml) | One alert per rule, with links to affected files and lines |
| Repository secrets | [repository-secrets.yaml](repository-secrets.yaml) | One alert per detected occurrence, with Trivy's masked match |
| Repository dependencies | [repository-dependencies.yaml](repository-dependencies.yaml) | One alert per package and advisory across dependency files |
| Installed host packages | [host-vulnerabilities.yaml](host-vulnerabilities.yaml) | One alert per package and advisory across the photo server, Racknerd, and Proxmox |

The repository workflow runs Trivy Action against the checked-out tree.
Misconfiguration coverage uses Trivy's bundled checks for supported IaC
and Dockerfiles.
Docker Compose has no built-in Trivy misconfiguration checks. The secret
scanner covers the current tree, including Markdown, examples, and tests.
[Gitleaks](../gitleaks/README.md) covers secrets in Git history.

Dependency scanning includes development and transitive Python packages from
`uv.lock` and other dependency files supported by Trivy.

The [host workflow](../../.github/workflows/trivy-host-scan.yml) scans Debian
packages in parallel. Racknerd and the photo server use the one-shot
[Trivy Compose service](compose.yml). For Proxmox, the runner
downloads the vulnerability database before bringing up WireGuard, reads the
inventory over SSH, and scans it with the Trivy CLI. Each scan reads
`/etc/debian_version` and `/var/lib/dpkg/status` and uses a refreshed
database. Trivy uses Debian advisories for this inventory, so coverage of
Proxmox vendor packages may be incomplete.

## Host connection setup

The job uses the GitHub `security` environment and the existing infrastructure
Infisical OIDC identity. Keep the `security` environment restricted to the
protected `main` branch. Each host environment in the Infisical
`infrastructure` project (`racknerd`, `photo-server`, and `proxmox`) needs
`IP_ADDRESS` and `SSH_KEY`. The `photo-server` environment also needs
`VPN_CONFIG`. The same WireGuard connection must reach both private hosts.
Set Proxmox's `IP_ADDRESS` to its LAN IP or direct DNS name
`proxmox-server.internal.jstockley.com`.

The host workflow pins the public ED25519 SSH host-key fingerprints for
Racknerd and the photo server. To update either pin, use
`ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub -E sha256` on the host's
trusted console and record the `SHA256:…` value in the workflow. Each run
accepts the SSH host key presented by the Proxmox address over WireGuard.

The `jackstockley` SSH account needs permission to use Docker Compose on
Racknerd and the photo server. On Proxmox, authorize the public key matching
its `SSH_KEY` for the `root` account, which reads both inventory files.
Racknerd and the photo server need access to the Trivy image and database
registries. The GitHub runner needs access to the Trivy CLI releases and
database registries.

## Alert reconciliation

The host job publishes one report only after all hosts return valid package
inventories. Scan errors leave the previous GitHub results in place, including
IaC parse errors that Trivy can log without returning a failure exit code.
A host vulnerability remains in the report while any host has a finding
that meets the reporting filters. The misconfiguration scan likewise keeps
a rule present while any reported occurrence remains. A complete scan with
zero reportable findings can close the category's prior alerts.

Dependency alerts remain open while any occurrence in a dependency file
meets the reporting filters. If a required inventory fails, the dependency
job leaves its previous GitHub results in place.

GitHub tracks each SARIF category independently. If the old Trivy categories
have existing analyses, verify the replacement reports on `main` before
retiring the obsolete analyses through GitHub's code scanning settings.
