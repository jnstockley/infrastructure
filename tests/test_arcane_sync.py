import json
import os
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
ENDPOINT = "https://arcane.example.test/api"
SYNCS = {
    "endpoint": ENDPOINT,
    "stacks": {
        "docker/photo-server/traefik/compose.yml": {
            "environment_id": "0",
            "sync_id": "traefik",
        },
        "docker/racknerd/traefik/compose.yml": {
            "environment_id": "racknerd-id",
            "sync_id": "racknerd-traefik",
        },
        "docker/racknerd/new-stack/compose.yml": {
            "environment_id": "racknerd-id",
            "sync_id": "new-stack",
        },
    },
}


@pytest.fixture
def run_sync(tmp_path):
    requests = tmp_path / "requests"
    curl = tmp_path / "curl"
    curl.write_text(
        "#!/usr/bin/env bash\n"
        "read -r header\n"
        '[[ "$header" == "X-Api-Key: test-key" ]] || exit 1\n'
        'url="${@: -1}"\n'
        'printf "%s\\n" "$url" >> "$REQUESTS"\n'
        'if [[ "$url" == *"/$FAILED_SYNC?action=sync" ]]; then\n'
        "    echo '{\"success\": false}'\n"
        "else\n"
        "    echo '{\"success\": true}'\n"
        "fi\n"
    )
    curl.chmod(0o755)

    def run(changed_paths, failed_sync=""):
        result = subprocess.run(
            ["bash", str(ROOT / "scripts/arcane-sync.sh")],
            check=False,
            input=json.dumps(SYNCS),
            text=True,
            capture_output=True,
            env={
                **os.environ,
                "PATH": f"{tmp_path}{os.pathsep}{os.environ['PATH']}",
                "ARCANE_API_KEY": "test-key",
                "CHANGED_PATHS": json.dumps(changed_paths),
                "REQUESTS": str(requests),
                "FAILED_SYNC": failed_sync,
            },
        )
        return result, requests.read_text().splitlines() if requests.exists() else []

    return run


def test_syncs_changed_stack_directories_once(run_sync):
    result, requests = run_sync(
        [
            "docker/photo-server/traefik/config/with spaces.yml",
            "docker/photo-server/traefik/config/deleted.yml",
            "docker/racknerd/new-stack/compose.yml",
            "docker/racknerd/retired/compose.yml",
            "docker/synology/traefik/compose.yml",
            "tf/arcane/gitops.tofu",
        ]
    )

    assert result.returncode == 0, result.stderr
    assert requests == [
        f"{ENDPOINT}/agents/0/gitops/syncs/traefik?action=sync",
        f"{ENDPOINT}/agents/racknerd-id/gitops/syncs/new-stack?action=sync",
    ]


def test_skips_push_without_a_managed_stack_change(run_sync):
    result, requests = run_sync(["tf/arcane/gitops.tofu", "docker/racknerd/README.md"])

    assert result.returncode == 0, result.stderr
    assert requests == []


def test_reports_failed_sync_and_attempts_remaining_stacks(run_sync):
    result, requests = run_sync(
        [
            "docker/photo-server/traefik/compose.yml",
            "docker/racknerd/new-stack/compose.yml",
        ],
        failed_sync="traefik",
    )

    assert result.returncode == 1
    assert "docker/photo-server/traefik/compose.yml" in result.stderr
    assert (
        requests[-1]
        == f"{ENDPOINT}/agents/racknerd-id/gitops/syncs/new-stack?action=sync"
    )
