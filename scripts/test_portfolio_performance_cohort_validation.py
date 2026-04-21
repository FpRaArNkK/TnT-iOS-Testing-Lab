#!/usr/bin/env python3

from __future__ import annotations

import hashlib
import json
import plistlib
import subprocess
import tempfile
import unittest
from pathlib import Path


SCRIPT = Path(__file__).with_name("validate_portfolio_performance_cohort.py")


class PortfolioPerformanceCohortValidationTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.root = Path(self.temporary_directory.name)
        self.repository = self.root / "repo"
        self.repository.mkdir()
        subprocess.run(["git", "init", "-q", self.repository], check=True)
        subprocess.run(
            ["git", "-C", self.repository, "config", "user.name", "Test"],
            check=True,
        )
        subprocess.run(
            ["git", "-C", self.repository, "config", "user.email", "test@example.com"],
            check=True,
        )
        (self.repository / "file").write_text("value")
        subprocess.run(["git", "-C", self.repository, "add", "file"], check=True)
        subprocess.run(
            ["git", "-C", self.repository, "commit", "-qm", "fixture"],
            check=True,
        )
        self.commit = subprocess.run(
            ["git", "-C", self.repository, "rev-parse", "HEAD"],
            check=True,
            capture_output=True,
            text=True,
        ).stdout.strip()
        self.app = self.root / "Profile.app"
        self.app.mkdir()
        with (self.app / "Info.plist").open("wb") as destination:
            plistlib.dump(
                {
                    "CFBundleExecutable": "TnTApp",
                    "TNTSourceCommit": self.commit,
                },
                destination,
            )
        (self.app / "TnTApp").write_bytes(b"profile")
        self.profile_digest = (
            "sha256:" + hashlib.sha256(b"profile").hexdigest()
        )
        self.udid = "physical-device-id"
        self.devices = self.root / "device.json"
        self.devices.write_text(json.dumps({
            "result": {
                "hardwareProperties": {
                    "deviceType": "iPhone",
                    "reality": "physical",
                    "marketingName": "iPhone 13 Pro",
                    "udid": self.udid,
                },
                "deviceProperties": {"osVersionNumber": "26.5.2"},
            }
        }))
        self.manifest = self.root / "cohort.json"
        self.server_build = "a" * 40
        self.write_manifest()

    def tearDown(self) -> None:
        self.temporary_directory.cleanup()

    def write_manifest(self, **overrides: str) -> None:
        fixed = {
            "deviceAnonymousId": (
                "sha256:" + hashlib.sha256(self.udid.encode()).hexdigest()
            ),
            "deviceModel": "iPhone 13 Pro",
            "iosVersion": "iOS 26.5.2",
            "appCommit": self.commit,
            "profileExecutableSha256": self.profile_digest,
            "releaseExecutableSha256": "sha256:" + "b" * 64,
            "fixtureServerBuild": self.server_build,
            "fixtureDatasetSha256": "sha256:" + "c" * 64,
            **overrides,
        }
        self.manifest.write_text(json.dumps({
            "contractId": "portfolio-performance-v1",
            "contractVersion": "1.2.0",
            "cohortId": "portfolio-performance-v1-test",
            "fixedFields": fixed,
            "attestation": {
                "repositoryCleanAtManifestCreation": True,
                "profileSourceCommitMatched": True,
                "releaseSourceCommitMatched": True,
                "rawDeviceIdentifierExcluded": True,
                "localPathsExcluded": True,
            },
        }))

    def run_script(self) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [
                "python3",
                str(SCRIPT),
                "--repository",
                str(self.repository),
                "--manifest",
                str(self.manifest),
                "--device-details",
                str(self.devices),
                "--profile-app",
                str(self.app),
                "--fixture-server-build",
                self.server_build,
                "--output",
                str(self.root / "receipt.json"),
            ],
            capture_output=True,
            text=True,
        )

    def test_accepts_matching_final_cohort(self) -> None:
        result = self.run_script()

        self.assertEqual(result.returncode, 0, result.stderr)
        receipt = json.loads((self.root / "receipt.json").read_text())
        self.assertTrue(receipt["passed"])
        self.assertNotIn(self.udid, (self.root / "receipt.json").read_text())

    def test_rejects_profile_digest_mismatch(self) -> None:
        self.write_manifest(profileExecutableSha256="sha256:" + "d" * 64)

        result = self.run_script()

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("profileExecutableSha256", result.stderr)

    def test_rejects_device_identity_mismatch(self) -> None:
        self.write_manifest(deviceModel="Different iPhone")

        result = self.run_script()

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("deviceModel", result.stderr)


if __name__ == "__main__":
    unittest.main()
