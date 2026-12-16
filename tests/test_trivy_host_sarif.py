import gzip
import hashlib
import json
import os
import subprocess
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "scripts/group-trivy-results.sh"
REPORT = "trivy-host-vulnerabilities.sarif"


def write_inventory(directory, host, vulnerabilities):
    inventory = {
        "SchemaVersion": 2,
        "Metadata": {"OS": {"Family": "debian"}},
        "Results": [
            {
                "Class": "os-pkgs",
                "Type": "debian",
                "Packages": [{"Name": "libexample"}],
                "Vulnerabilities": vulnerabilities,
            }
        ],
    }
    (directory / f"trivy-{host}.json").write_text(json.dumps(inventory))


def generate_report(directory, *, check=True):
    return subprocess.run(
        ["bash", str(SCRIPT), "host", str(directory)],
        check=check,
        capture_output=True,
        text=True,
    )


def test_host_advisories_use_rule_help_and_keep_stable_identity(tmp_path):
    photo = {
        "VulnerabilityID": "CVE-2026-1234",
        "PkgName": "libexample",
        "Severity": "HIGH",
        "InstalledVersion": "1:2.0|local",
        "FixedVersion": "1:2.1",
        "PkgIdentifier": {"PURL": "pkg:deb/debian/libexample@2.0?arch=amd64"},
        "Description": "Example advisory.",
        "PrimaryURL": "https://example.com/advisory",
    }
    racknerd = photo | {
        "Severity": "CRITICAL",
        "InstalledVersion": "1:2.2",
        "FixedVersion": "1:2.3",
        "PkgIdentifier": {"PURL": "pkg:deb/debian/libexample@2.2?arch=arm64"},
    }
    photo_only = {"VulnerabilityID": "CVE-2026-5678"}
    photo_only |= {
        key: photo[key]
        for key in ("PkgName", "Severity", "InstalledVersion", "FixedVersion")
    }
    write_inventory(tmp_path, "photo-server", [photo, photo, photo_only])
    write_inventory(tmp_path, "racknerd", [racknerd])

    completed = generate_report(tmp_path)
    report = json.loads((tmp_path / REPORT).read_text())
    assert report["version"] == "2.1.0"
    (run,) = report["runs"]
    rule, single_host_rule = run["tool"]["driver"]["rules"]
    result, single_host_result = run["results"]

    fingerprint = hashlib.sha256(b'["debian","libexample","CVE-2026-1234"]').hexdigest()
    assert (
        result["ruleId"] == rule["id"] == f"CVE-2026-1234/libexample/{fingerprint[:12]}"
    )
    assert result["ruleIndex"] == 0
    assert result["partialFingerprints"]["primaryLocationLineHash"] == (
        f"{fingerprint[:16]}:1"
    )
    assert result["message"] == {"text": "CVE-2026-1234 in libexample"}
    assert rule["properties"]["tags"] == [
        "security",
        "vulnerability",
        "host",
        "CRITICAL",
        "photo-server",
        "racknerd",
    ]
    markdown = rule["help"]["markdown"]
    assert (
        markdown.count(
            r"| CRITICAL | libexample | photo-server | amd64 | 1:2.0\|local | 1:2.1 |"
        )
        == 1
    )
    assert "| CRITICAL | libexample | racknerd | arm64 | 1:2.2 | 1:2.3 |" in markdown
    assert "[CVE-2026-1234](<https://example.com/advisory>)" in markdown
    assert (
        "photo-server (amd64) | Installed version 1:2.0|local" in rule["help"]["text"]
    )
    assert "Example advisory." in markdown

    assert single_host_result["ruleId"] == single_host_rule["id"]
    assert single_host_result["ruleIndex"] == 1
    assert "racknerd" not in single_host_rule["properties"]["tags"]
    assert "| photo-server | — |" in single_host_rule["help"]["markdown"]
    assert "https://" not in single_host_rule["help"]["markdown"]
    assert "gzip bytes" in completed.stdout
    assert len(gzip.compress(json.dumps(report).encode())) < 10_000_000


def test_clean_host_inventories_produce_an_empty_run(tmp_path):
    write_inventory(tmp_path, "photo-server", [])
    write_inventory(tmp_path, "racknerd", [])

    generate_report(tmp_path)

    (run,) = json.loads((tmp_path / REPORT).read_text())["runs"]
    assert run["results"] == run["tool"]["driver"]["rules"] == []


def test_oversized_host_sarif_fails_before_publishing(tmp_path, monkeypatch):
    write_inventory(tmp_path, "photo-server", [])
    write_inventory(tmp_path, "racknerd", [])
    mock_gzip = tmp_path / "gzip"
    mock_gzip.write_text("#!/bin/sh\ncat >/dev/null\nhead -c 9900001 /dev/zero\n")
    mock_gzip.chmod(0o700)
    monkeypatch.setenv("PATH", f"{tmp_path}{os.pathsep}{os.environ['PATH']}")

    completed = generate_report(tmp_path, check=False)

    assert completed.returncode != 0
    assert "Host SARIF is too large to upload: 9900001 gzip bytes" in completed.stderr
    assert not (tmp_path / REPORT).exists()
