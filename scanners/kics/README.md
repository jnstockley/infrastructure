# KICS

[Security scanners](../README.md) · [Scan script](../../scripts/security.sh)

KICS checks infrastructure-as-code files for misconfigurations. The
[Compose file](compose.yml) defines the image, scan scope, and excluded
queries for this repository.

## Run a local scan

Use Docker Compose with a running Docker daemon and registry access.
Run the helper from the repository root.

```bash
bash scripts/security.sh
```

The helper runs KICS in a one-shot container and writes reports to the
repository root through the checkout mount.
