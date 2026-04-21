#!/usr/bin/env python3

from __future__ import annotations

import hashlib
import json
import plistlib
import subprocess
import tempfile
import unittest
from pathlib import Path


SCRIPT = Path(__file__).with_name(
    "create_portfolio_performance_cohort_manifest.py"
)
DEVICE_UDID = "00008110-001A446021D3801E"
SERVER_COMMIT = "f" * 40


class PortfolioPerformanceCohortManifestTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.root = Path(self.temporary_directory.name)
        self.repository = self.root / "repository"
        self.private = self.root / "private"
        self.repository.mkdir()
        self.private.mkdir()

        subprocess.run(["git", "init", "-q", self.repository], check=True)
        subprocess.run(
            ["git", "-C", self.repository, "config", "user.email", "test@example.com"],
            check=True,
        )
        subprocess.run(
            ["git", "-C", self.repository, "config", "user.name", "Test"],
            check=True,
        )
        (self.repository / "tracked.txt").write_text("tracked\n")
        subprocess.run(
            ["git", "-C", self.repository, "add", "tracked.txt"],
            check=True,
        )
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

        self.contract = self.root / "contract.json"
        self.contract.write_text(
            json.dumps(
                {
                    "contractId": "portfolio-performance-v1",
                    "contractVersion": "1.2.0",
                    "cohort": {
                        "fixedFields": [
                            "deviceAnonymousId",
                            "deviceModel",
                            "iosVersion",
                            "appCommit",
                            "profileExecutableSha256",
                            "releaseExecutableSha256",
                            "fixtureServerBuild",
                            "fixtureDatasetSha256",
                        ]
                    },
                }
            )
        )
        self.devices = self.root / "devices.json"
        self.devices.write_text(
            json.dumps(
                {
                    "result": {
                        "devices": [
                            {
                                "identifier": "device-core-id",
                                "deviceProperties": {
                                    "name": "Test iPhone",
                                    "osVersionNumber": "26.5.2",
                                },
                                "hardwareProperties": {
                                    "deviceType": "iPhone",
                                    "reality": "physical",
                                    "marketingName": "iPhone 13 Pro",
                                    "udid": DEVICE_UDID,
                                },
                            }
                        ]
                    }
                }
            )
        )
        self.fixture_dataset = self.root / "fixture-dataset.json"
        self.fixture_dataset_value = {
            "id": "two-surface-image-performance-v1",
            "measurementDate": "2026-03-24",
        }
        self.fixture_dataset.write_text(json.dumps(self.fixture_dataset_value))
        fixture_payload = json.dumps(
            self.fixture_dataset_value,
            separators=(",", ":"),
            sort_keys=True,
        ).encode()
        self.fixture_digest = f"sha256:{hashlib.sha256(fixture_payload).hexdigest()}"
        self.profile_app = self.make_app("Profile.app", b"profile", self.commit)
        self.release_app = self.make_app("Release.app", b"release", self.commit)

    def tearDown(self) -> None:
        self.temporary_directory.cleanup()

    def make_app(self, name: str, executable: bytes, commit: str) -> Path:
        app = self.root / name
        app.mkdir()
        executable_name = "TnTApp"
        with (app / "Info.plist").open("wb") as destination:
            plistlib.dump(
                {
                    "CFBundleExecutable": executable_name,
                    "TNTSourceCommit": commit,
                },
                destination,
            )
        (app / executable_name).write_bytes(executable)
        return app

    def command(self, output: Path) -> list[str]:
        return [
            "python3",
            str(SCRIPT),
            "--repository",
            str(self.repository),
            "--contract",
            str(self.contract),
            "--device-details",
            str(self.devices),
            "--device-selector",
            "device-core-id",
            "--profile-app",
            str(self.profile_app),
            "--release-app",
            str(self.release_app),
            "--fixture-server-build",
            SERVER_COMMIT,
            "--fixture-dataset",
            str(self.fixture_dataset),
            "--created-at",
            "2026-04-15T18:00:00+09:00",
            "--output",
            str(output),
        ]

    def test_generates_deterministic_anonymous_manifest(self) -> None:
        output = self.private / "cohort-private.json"

        result = subprocess.run(
            self.command(output),
            check=True,
            capture_output=True,
            text=True,
        )

        manifest = json.loads(output.read_text())
        serialized = output.read_text()
        self.assertEqual(result.stdout.strip(), str(output.resolve()))
        self.assertRegex(
            manifest["cohortId"],
            r"^portfolio-performance-v1-[0-9a-f]{16}$",
        )
        self.assertEqual(manifest["fixedFields"]["appCommit"], self.commit)
        self.assertEqual(
            manifest["fixedFields"]["deviceModel"],
            "iPhone 13 Pro",
        )
        self.assertEqual(manifest["fixedFields"]["iosVersion"], "iOS 26.5.2")
        self.assertEqual(
            manifest["fixedFields"]["fixtureDatasetSha256"],
            self.fixture_digest,
        )
        self.assertNotIn(DEVICE_UDID, serialized)
        self.assertNotIn(str(self.repository), serialized)
        self.assertNotIn(str(self.profile_app), serialized)
        self.assertEqual(output.stat().st_mode & 0o777, 0o600)

    def test_rejects_private_output_inside_repository(self) -> None:
        output = self.repository / "cohort-private.json"

        result = subprocess.run(
            self.command(output),
            capture_output=True,
            text=True,
        )

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("outside the repository", result.stderr)
        self.assertFalse(output.exists())

    def test_rejects_app_built_from_another_commit(self) -> None:
        self.release_app = self.make_app("WrongRelease.app", b"release", "a" * 40)
        output = self.private / "cohort-private.json"

        result = subprocess.run(
            self.command(output),
            capture_output=True,
            text=True,
        )

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Release app source commit", result.stderr)
        self.assertFalse(output.exists())

    def test_refuses_to_overwrite_existing_manifest(self) -> None:
        output = self.private / "cohort-private.json"
        output.write_text("keep")

        result = subprocess.run(
            self.command(output),
            capture_output=True,
            text=True,
        )

        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(output.read_text(), "keep")

    def test_rejects_dirty_repository(self) -> None:
        (self.repository / "untracked.txt").write_text("dirty\n")
        output = self.private / "cohort-private.json"

        result = subprocess.run(
            self.command(output),
            capture_output=True,
            text=True,
        )

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("repository must be clean", result.stderr)
        self.assertFalse(output.exists())


if __name__ == "__main__":
    unittest.main()
