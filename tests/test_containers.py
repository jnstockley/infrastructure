import os
import subprocess
from pathlib import Path

import pytest
import yaml
from testcontainers.core.container import DockerContainer

from . import logger

COMPOSE_HOSTS = ("docker/racknerd/", "docker/photo-server/", "docker/synology/")


def service_images(compose: str) -> dict[str, str]:
    services = yaml.safe_load(compose)["services"]
    return {
        name: service["image"]
        for name, service in services.items()
        if "image" in service
    }


def changed_images(path: str, base_sha: str | None) -> set[str]:
    current = service_images(Path(path).read_text())
    previous = {}
    if base_sha:
        base_path = subprocess.check_output(
            ["git", "ls-tree", "--name-only", base_sha, "--", path], text=True
        )
        if base_path:
            previous = service_images(
                subprocess.check_output(
                    ["git", "show", f"{base_sha}:{path}"], text=True
                )
            )

    return {
        image for service, image in current.items() if previous.get(service) != image
    }


def smoke_cases(files: str, base_sha: str | None) -> list[tuple[str, str]]:
    return [
        (path, image)
        for path in files.split(",")
        if path.startswith(COMPOSE_HOSTS) and Path(path).name == "compose.yml"
        for image in sorted(changed_images(path, base_sha))
    ]


@pytest.mark.parametrize(
    ("path", "image"),
    smoke_cases(os.environ.get("FILES", ""), os.environ.get("BASE_SHA")),
)
def test_container(path: str, image: str) -> None:
    logger.info("Starting %s from %s", image, path)
    with DockerContainer(image):
        pass
