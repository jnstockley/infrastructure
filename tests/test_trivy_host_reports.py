import hashlib
import json
import subprocess
from pathlib import Path

import pytest

GROUP_REPORTS = Path(__file__).resolve().parents[1] / "scripts/group-trivy-results.sh"
HOSTS = ("photo-server", "racknerd", "proxmox")


@pytest.fixture
def host_reports(tmp_path):
    report = {
        "SchemaVersion": 2,
        "Metadata": {"OS": {"Family": "debian"}},
        "Results": [
            {
                "Class": "os-pkgs",
                "Type": "debian",
                "Packages": [{"Name": "example"}],
                "Vulnerabilities": [
                    {
                        "VulnerabilityID": "CVE-2000-0001",
                        "PkgName": "example",
                        "InstalledVersion": "1.0",
                        "FixedVersion": "1.1",
                        "Severity": "HIGH",
                    }
                ],
            }
        ],
    }
    for host in HOSTS:
        (tmp_path / f"trivy-{host}.json").write_text(json.dumps(report))
    return tmp_path


def test_proxmox_joins_existing_host_alert(host_reports):
    subprocess.run(["bash", GROUP_REPORTS, "host", host_reports], check=True)

    sarif = json.loads((host_reports / "trivy-host-vulnerabilities.sarif").read_text())
    (run,) = sarif["runs"]
    (rule,) = run["tool"]["driver"]["rules"]
    (result,) = run["results"]
    for host in HOSTS:
        assert host in rule["properties"]["tags"]
        assert f"| {host} |" in rule["help"]["markdown"]

    previous_key = b'["debian","example","CVE-2000-0001"]'
    previous_hash = hashlib.sha256(previous_key).hexdigest()
    assert result["ruleId"] == f"CVE-2000-0001/example/{previous_hash[:12]}"
    assert result["partialFingerprints"]["primaryLocationLineHash"] == (
        f"{previous_hash[:16]}:1"
    )


@pytest.mark.parametrize("prox_report", [None, '{"SchemaVersion":2,"Results":[]}'])
def test_proxmox_requires_a_valid_inventory(host_reports, prox_report):
    inventory = host_reports / "trivy-proxmox.json"
    if prox_report is None:
        inventory.unlink()
    else:
        inventory.write_text(prox_report)

    result = subprocess.run(
        ["bash", GROUP_REPORTS, "host", host_reports],
        check=False,
        capture_output=True,
        text=True,
    )
    assert result.returncode != 0
    assert "proxmox" in result.stderr
    assert not (host_reports / "trivy-host-vulnerabilities.sarif").exists()
