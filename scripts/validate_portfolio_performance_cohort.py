#!/usr/bin/env python3

from __future__ import annotations

import argparse
import hashlib
import json
import plistlib
import subprocess
from pathlib import Path
from typing import Any


class CohortValidationError(ValueError):
    pass


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return f"sha256:{digest.hexdigest()}"


def sha256_text(value: str) -> str:
    return f"sha256:{hashlib.sha256(value.encode()).hexdigest()}"


def load_object(path: Path) -> dict[str, Any]:
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        raise CohortValidationError(f"could not read JSON: {path}") from error
    if not isinstance(value, dict):
        raise CohortValidationError(f"JSON root must be an object: {path}")
    return value


def repository_commit(repository: Path) -> str:
    result = subprocess.run(
        ["git", "-C", str(repository), "rev-parse", "HEAD"],
        check=True,
        capture_output=True,
        text=True,
    )
    return result.stdout.strip()


def selected_device(details: dict[str, Any]) -> dict[str, Any]:
    result = details.get("result")
    if not isinstance(result, dict):
        raise CohortValidationError("device details have no result object")
    devices = result.get("devices")
    if isinstance(devices, list):
        candidates = [
            value for value in devices
            if isinstance(value, dict)
            and value.get("hardwareProperties", {}).get("deviceType") == "iPhone"
            and value.get("hardwareProperties", {}).get("reality", "physical")
            == "physical"
        ]
        if len(candidates) != 1:
            raise CohortValidationError(
                "device details must identify exactly one physical iPhone"
            )
        return candidates[0]
    return result


def device_identity(details: dict[str, Any]) -> dict[str, str]:
    device = selected_device(details)
    hardware = device.get("hardwareProperties", {})
    properties = device.get("deviceProperties", {})
    udid = hardware.get("udid")
    model = hardware.get("marketingName") or hardware.get("productType")
    version = properties.get("osVersionNumber") or properties.get("osVersion")
    if not all(isinstance(value, str) and value for value in (udid, model, version)):
        raise CohortValidationError("physical iPhone identity is incomplete")
    return {
        "deviceAnonymousId": sha256_text(udid),
        "deviceModel": model,
        "iosVersion": f"iOS {version.removeprefix('iOS ')}",
    }


def profile_identity(app: Path) -> dict[str, str]:
    try:
        with (app / "Info.plist").open("rb") as source:
            info = plistlib.load(source)
    except (OSError, plistlib.InvalidFileException) as error:
        raise CohortValidationError("Profile app Info.plist is not readable") from error
    executable_name = info.get("CFBundleExecutable")
    source_commit = info.get("TNTSourceCommit")
    if not isinstance(executable_name, str) or not executable_name:
        raise CohortValidationError("Profile app has no CFBundleExecutable")
    if not isinstance(source_commit, str) or not source_commit:
        raise CohortValidationError("Profile app has no TNTSourceCommit")
    executable = app / executable_name
    if not executable.is_file() or executable.is_symlink():
        raise CohortValidationError("Profile executable is not a regular file")
    return {
        "appCommit": source_commit,
        "profileExecutableSha256": sha256_file(executable),
    }


def validate(
    repository: Path,
    manifest_path: Path,
    device_details_path: Path,
    profile_app: Path,
    fixture_server_build: str,
) -> dict[str, Any]:
    manifest = load_object(manifest_path)
    if manifest.get("contractId") != "portfolio-performance-v1":
        raise CohortValidationError("unexpected cohort contract ID")
    if manifest.get("contractVersion") != "1.2.0":
        raise CohortValidationError("unexpected cohort contract version")
    fixed = manifest.get("fixedFields")
    if not isinstance(fixed, dict):
        raise CohortValidationError("cohort fixedFields are missing")
    expected = {
        **device_identity(load_object(device_details_path)),
        **profile_identity(profile_app),
        "fixtureServerBuild": fixture_server_build,
    }
    expected["appCommit"] = repository_commit(repository)
    mismatches = [
        field for field, value in expected.items()
        if fixed.get(field) != value
    ]
    if mismatches:
        raise CohortValidationError(
            "cohort fixed field mismatch: " + ", ".join(sorted(mismatches))
        )
    for digest_field in (
        "releaseExecutableSha256",
        "fixtureDatasetSha256",
    ):
        value = fixed.get(digest_field)
        if (
            not isinstance(value, str)
            or len(value) != 71
            or not value.startswith("sha256:")
        ):
            raise CohortValidationError(
                f"cohort {digest_field} is not a SHA-256 digest"
            )
    attestation = manifest.get("attestation")
    if (
        not isinstance(attestation, dict)
        or attestation.get("repositoryCleanAtManifestCreation") is not True
        or attestation.get("profileSourceCommitMatched") is not True
        or attestation.get("releaseSourceCommitMatched") is not True
        or attestation.get("rawDeviceIdentifierExcluded") is not True
        or attestation.get("localPathsExcluded") is not True
    ):
        raise CohortValidationError("cohort attestation is incomplete")
    return {
        "schemaVersion": 1,
        "contractId": manifest["contractId"],
        "contractVersion": manifest["contractVersion"],
        "cohortId": manifest.get("cohortId"),
        "cohortManifestSha256": sha256_file(manifest_path),
        "validatedFixedFields": sorted(expected),
        "passed": True,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repository", type=Path, required=True)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--device-details", type=Path, required=True)
    parser.add_argument("--profile-app", type=Path, required=True)
    parser.add_argument("--fixture-server-build", required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    try:
        result = validate(
            args.repository.resolve(),
            args.manifest.resolve(),
            args.device_details.resolve(),
            args.profile_app.resolve(),
            args.fixture_server_build,
        )
        if args.output.exists():
            raise CohortValidationError("validation receipt already exists")
        args.output.write_text(
            json.dumps(result, indent=2, sort_keys=True) + "\n",
            encoding="utf-8",
        )
    except (
        CohortValidationError,
        OSError,
        subprocess.CalledProcessError,
    ) as error:
        print(f"Cohort validation failed: {error}", file=__import__("sys").stderr)
        return 1
    print(args.output.resolve())
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
