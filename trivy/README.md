# Trivy scanning

GitHub Actions publishes Trivy results for `main` under **Security and quality
→ Code scanning**. Pull requests run the repository scans and report their
workflow status. Each scanner reads its own YAML configuration.
Repository misconfiguration and secret scans report all severities.
Host and dependency vulnerability scans report HIGH and CRITICAL findings
with an available fix.

| Scan | Configuration | Alert identity |
| --- | --- | --- |
| Repository misconfigurations | [repository-misconfig.yaml](repository-misconfig.yaml) | One alert per rule, with links to affected files and lines |
| Repository secrets | [repository-secrets.yaml](repository-secrets.yaml) | One alert per detected occurrence, with Trivy's masked match |
| Repository dependencies | [repository-dependencies.yaml](repository-dependencies.yaml) | One alert per package and advisory across dependency files and OpenTofu binaries |
| Installed host packages | [host-vulnerabilities.yaml](host-vulnerabilities.yaml) | One alert per package and advisory across the photo server and Racknerd |

The repository workflow runs Trivy Action against the checked-out tree.
Misconfiguration coverage uses Trivy's bundled checks for supported IaC
and Dockerfiles.
Docker Compose has no built-in Trivy misconfiguration checks. The secret
scanner covers the current tree, including Markdown, examples, and tests.
GitHub's native secret scanning provides
separate history scanning where enabled.

Dependency scanning includes development and transitive Python packages from
`uv.lock` and other dependency files supported by Trivy. CI installs the
version in `tf/.opentofu-version` and downloads the Linux providers pinned
in each root's `.terraform.lock.hcl`. Trivy checks the Go modules and Go
standard library identified in those binaries. Provider and CLI advisories
depend on whether Trivy can identify the component version in the binary
and match it to an advisory. The job skips backend initialization and scans
the provider binaries without executing them.

The [host workflow](../.github/workflows/trivy-host-scan.yml) runs both Debian
package scans in parallel using the one-shot [Compose service](compose.yml).
The Trivy container receives read-only access to `/etc/debian_version` and
`/var/lib/dpkg/status`. Each scan refreshes the vulnerability database.

## Host connection setup

The job uses the GitHub `security` environment and the existing infrastructure
Infisical OIDC identity. Keep the `security` environment restricted to the
protected `main` branch. Each Infisical host environment (`racknerd` and
`photo-server`) needs `IP_ADDRESS`, `SSH_KEY`, and `SSH_KNOWN_HOSTS`.
The photo server also needs `VPN_CONFIG`.

Set `SSH_KNOWN_HOSTS` to an OpenSSH known-hosts entry for the exact
`IP_ADDRESS` value. Verify the server's public host key through a trusted
console before adding or rotating the pin. The SSH account needs permission
to use Docker Compose, and the hosts need access to the Trivy image and
database registries.

## Alert reconciliation

The host job publishes one report only after both hosts return valid package
inventories. Scan errors leave the previous GitHub results in place, including
IaC parse errors that Trivy can log without returning a failure exit code.
A host vulnerability remains in the report while either host has a finding
that meets the reporting filters. The misconfiguration scan likewise keeps
a rule present while any reported occurrence remains. A complete scan with
zero reportable findings can close the category's prior alerts.

Dependency alerts remain open while any occurrence meets the reporting
filters in a dependency file, the OpenTofu CLI, or a provider. If a required
inventory fails, the dependency job leaves its previous GitHub results in
place.

GitHub tracks each SARIF category independently. If the old Trivy categories
have existing analyses, verify the replacement reports on `main` before
retiring the obsolete analyses through GitHub's code scanning settings.
