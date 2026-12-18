# Gitleaks

[Security scanners](../README.md) · [Scan workflow](../../.github/workflows/trivy-scan.yml)

Gitleaks scans Git commit patches for secrets, including credentials added
and then deleted before the end of a change. It runs in a one-shot
[Compose service](compose.yml) with a read-only checkout and no container
network access.

## Run and review a scan

CI scans introduced commits on PRs to `main` or `beta` and pushes to `main`.
For a full-history scan, open **Actions → Trivy Security Scanning → Run
workflow**, choose the branch or tag, and select `gitleaks` or `all`.

The workflow publishes redacted SARIF to **Security and quality → Code
scanning** before failing the job on findings. Full-history and commit-range
reports use separate categories so a clean commit-range report does not close
alerts from full-history scans. Use the commit hash in a finding to locate
the original occurrence if the file has since moved or been deleted.

## Validate the Compose file

With Docker Compose available, run this from the repository root to check
the service configuration without starting the container.

```bash
docker compose -f scanners/gitleaks/compose.yml config --quiet
```
