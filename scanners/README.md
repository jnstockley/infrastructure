# Security scanners

[Repository overview](../README.md) · [Automation](../.github/README.md)

Each scanner has its own directory with its Compose definition and any
scanner-specific configuration. The containers run on demand. Renovate
tracks image versions and digests in the Compose files under the repository's
[dependency update policy](../.github/README.md#security-reports-and-dependency-updates).

| Scanner | Scope | Where to find results |
| --- | --- | --- |
| [Trivy](trivy/README.md) | Repository misconfigurations, secrets in the checkout, dependency vulnerabilities, and installed Debian packages | GitHub **Security and quality → Code scanning** |
| [Gitleaks](gitleaks/README.md) | Secrets in commits introduced by PRs and pushes, or in the selected ref's history on manual runs | GitHub **Security and quality → Code scanning** |
| [KICS](kics/README.md) | Infrastructure-as-code misconfigurations in the local checkout | Reports at the repository root |
