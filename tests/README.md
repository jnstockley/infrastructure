# Infrastructure tests

[Repository overview](../README.md) · [Docker guide](../docker/README.md)

## Container image smoke checks

[test_containers.py](test_containers.py) reads Compose service image
references and uses Testcontainers to try starting each selected image.
This catches unavailable or immediately failing images.

### Run locally

Use the Python version in [`.python-version`](../.python-version) with `uv`,
a working Docker daemon, network access to image
registries, and authentication for any private images:

```bash
uv sync
FILES=docker/racknerd/api/compose.yml uv run pytest tests/test_containers.py
```

For multiple files, use a comma-separated value without spaces:

```bash
FILES=docker/racknerd/api/compose.yml,docker/photo-server/immich/compose.yml uv run pytest tests/test_containers.py
```

`FILES` selects `compose.yml` files under `docker/racknerd/`,
`docker/photo-server/`, and `docker/synology/`. Local runs test every
distinct service image in each selected file. Set `BASE_SHA` to a Git commit
to test only image references that changed from that commit.

### What the check actually does

The YAML loader resolves anchors, including service definitions that share
an image. The helper runs each selected reference once per Compose file.
Services built from a local Dockerfile without an image reference are
outside the smoke check.

The container starts without the Compose project's environment files,
networks, bind mounts, capabilities, ports, service dependencies, or
application-specific credentials. No explicit application readiness
assertion is made. A successful run does not prove that the stack starts
or that a database migration is safe.

Pair this smoke check with Compose configuration validation using the
intended host environment:

```bash
docker compose -f docker/racknerd/api/compose.yml config --quiet
```

Then verify health and real access paths after an authorized deployment.
Configuration validation alone does not start containers.

### CI and maintenance

[The compatibility workflow](../.github/workflows/docker-compatibility.yml)
runs for every PR to `main` or `beta`. It obtains the file list through
`diffs-no-merge.sh` and compares each service image with the PR base.
When no covered Compose files changed, the smoke-test job shows as skipped
and the required Docker compatibility check passes if change detection
succeeded.

## Trivy host reporting

Run `uv run pytest tests/test_trivy_host_reports.py` with Bash, jq, gzip, and
`sha256sum` available. The tests use sample inventories to check alert
grouping, fingerprint stability, and behavior when an inventory is missing
or invalid.

Add or update tests when changing deployment logic, image selection, or
validation scripts. **Review this guide with every testing change** and
update its scope, prerequisites, examples, and limitations in the same
change. Follow [the documentation checklist](../docs/documentation.md).
