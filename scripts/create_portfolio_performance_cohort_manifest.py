#!/usr/bin/env python3

from __future__ import annotations

import argparse
import hashlib
import json
import os
import plistlib
import re
import subprocess
from datetime import datetime
from pathlib import Path
from typing import Any


COMMIT_PATTERN = re.compile(r"^[0-9a-f]{40}$")
EXPECTED_FIXED_FIELDS = (
    "deviceAnonymousId",
    "deviceModel",
    "iosVersion",
    "appCommit",
    "profileExecutableSha256",
    "releaseExecutableSha256",
    "fixtureServerBuild",
    "fixtureDatasetSha256",
)


class ManifestError(ValueError):
    pass


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return f"sha256:{digest.hexdigest()}"


def canonical_sha256(value: Any) -> str:
    payload = json.dumps(
        value,
        ensure_ascii=False,
        separators=(",", ":"),
        sort_keys=True,
    ).encode()
    return f"sha256:{hashlib.sha256(payload).hexdigest()}"


def sha256_text(value: str) -> str:
    return f"sha256:{hashlib.sha256(value.encode()).hexdigest()}"


def load_json(path: Path) -> dict[str, Any]:
    try:
        value = json.loads(path.read_text())
    except (OSError, json.JSONDecodeError) as error:
        raise ManifestError(f"could not read JSON: {path}") from error
    if not isinstance(value, dict):
        raise ManifestError(f"JSON root must be an object: {path}")
    return value


def repository_commit(repository: Path) -> str:
    result = subprocess.run(
        ["git", "-C", str(repository), "rev-parse", "HEAD"],
        check=True,
        capture_output=True,
        text=True,
    )
    commit = result.stdout.strip()
    if COMMIT_PATTERN.fullmatch(commit) is None:
        raise ManifestError("repository HEAD is not a 40-character commit")
    return commit


def repository_is_clean(repository: Path) -> bool:
    result = subprocess.run(
        [
            "git",
            "-C",
            str(repository),
            "status",
            "--porcelain=v1",
            "--untracked-files=all",
        ],
        check=True,
        capture_output=True,
        text=True,
    )
    return not result.stdout.strip()


def resolve_private_output(repository: Path, output: Path) -> Path:
    repository = repository.resolve()
    output = output.expanduser().resolve()
    try:
        output.relative_to(repository)
    except ValueError:
        pass
    else:
        raise ManifestError("private cohort manifest must be outside the repository")
    if output.exists():
        raise ManifestError("private cohort manifest output already exists")
    if not output.parent.is_dir():
        raise ManifestError("private cohort manifest parent directory does not exist")
    return output


def select_physical_iphone(
    device_details: dict[str, Any],
    selector: str | None,
) -> dict[str, Any]:
    devices = device_details.get("result", {}).get("devices")
    if not isinstance(devices, list):
        raise ManifestError("device details do not contain a device list")

    iphones = [
        device
        for device in devices
        if isinstance(device, dict)
        and device.get("hardwareProperties", {}).get("deviceType") == "iPhone"
        and device.get("hardwareProperties", {}).get("reality", "physical")
        == "physical"
    ]
    if selector is not None:
        iphones = [
            device
            for device in iphones
            if selector
            in {
                device.get("identifier"),
                device.get("hardwareProperties", {}).get("udid"),
                device.get("deviceProperties", {}).get("name"),
            }
        ]

    if not iphones:
        raise ManifestError("no matching physical iPhone was found")
    if len(iphones) != 1:
        raise ManifestError("device selector must identify exactly one physical iPhone")
    return iphones[0]


def device_fixed_fields(device: dict[str, Any]) -> dict[str, str]:
    hardware = device.get("hardwareProperties", {})
    properties = device.get("deviceProperties", {})
    udid = hardware.get("udid")
    model = hardware.get("marketingName") or hardware.get("productType")
    version = properties.get("osVersionNumber") or properties.get("osVersion")
    if not all(isinstance(value, str) and value for value in (udid, model, version)):
        raise ManifestError("selected iPhone is missing identity fields")
    version = version.removeprefix("iOS ")
    return {
        "deviceAnonymousId": sha256_text(udid),
        "deviceModel": model,
        "iosVersion": f"iOS {version}",
    }


def app_identity(app: Path, expected_commit: str, label: str) -> dict[str, str]:
    app = app.expanduser().resolve()
    info_path = app / "Info.plist"
    try:
        with info_path.open("rb") as source:
            info = plistlib.load(source)
    except (OSError, plistlib.InvalidFileException) as error:
        raise ManifestError(f"{label} app has no readable Info.plist") from error

    executable_name = info.get("CFBundleExecutable")
    source_commit = info.get("TNTSourceCommit")
    if not isinstance(executable_name, str) or not executable_name:
        raise ManifestError(f"{label} app has no CFBundleExecutable")
    if (
        not isinstance(source_commit, str)
        or COMMIT_PATTERN.fullmatch(source_commit) is None
    ):
        raise ManifestError(f"{label} app has no valid TNTSourceCommit")
    if source_commit != expected_commit:
        raise ManifestError(f"{label} app source commit does not match repository HEAD")

    executable = app / executable_name
    if not executable.is_file():
        raise ManifestError(f"{label} app executable does not exist")
    return {
        "sourceCommit": source_commit,
        "executableSha256": sha256_file(executable),
    }


def validate_contract(contract: dict[str, Any]) -> None:
    if contract.get("contractId") != "portfolio-performance-v1":
        raise ManifestError("unexpected performance contract ID")
    fixed_fields = contract.get("cohort", {}).get("fixedFields")
    if fixed_fields != list(EXPECTED_FIXED_FIELDS):
        raise ManifestError("performance contract fixed fields do not match the generator")


def build_manifest(args: argparse.Namespace) -> dict[str, Any]:
    repository = args.repository.expanduser().resolve()
    contract = load_json(args.contract)
    validate_contract(contract)
    device = select_physical_iphone(load_json(args.device_details), args.device_selector)

    commit = repository_commit(repository)
    if not repository_is_clean(repository):
        raise ManifestError("repository must be clean before cohort manifest creation")
    profile = app_identity(args.profile_app, commit, "Profile")
    release = app_identity(args.release_app, commit, "Release")
    fixture_server_build = args.fixture_server_build
    if COMMIT_PATTERN.fullmatch(fixture_server_build) is None:
        raise ManifestError("fixture server build must be a 40-character commit")

    fixed_fields = {
        **device_fixed_fields(device),
        "appCommit": commit,
        "profileExecutableSha256": profile["executableSha256"],
        "releaseExecutableSha256": release["executableSha256"],
        "fixtureServerBuild": fixture_server_build,
        "fixtureDatasetSha256": canonical_sha256(load_json(args.fixture_dataset)),
    }
    identity_digest = canonical_sha256(fixed_fields)
    return {
        "schemaVersion": 1,
        "contractId": contract["contractId"],
        "contractVersion": contract["contractVersion"],
        "contractSha256": sha256_file(args.contract),
        "cohortId": f"{contract['contractId']}-{identity_digest.removeprefix('sha256:')[:16]}",
        "createdAt": args.created_at
        or datetime.now().astimezone().isoformat(timespec="seconds"),
        "fixedFields": fixed_fields,
        "attestation": {
            "fixedFieldsSha256": identity_digest,
            "repositoryCleanAtManifestCreation": True,
            "profileSourceCommitMatched": True,
            "releaseSourceCommitMatched": True,
            "rawDeviceIdentifierExcluded": True,
            "localPathsExcluded": True,
        },
    }


def write_manifest(path: Path, value: dict[str, Any]) -> None:
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL
    descriptor = os.open(path, flags, 0o600)
    try:
        with os.fdopen(descriptor, "w") as destination:
            json.dump(value, destination, ensure_ascii=False, indent=2)
            destination.write("\n")
    except BaseException:
        try:
            path.unlink()
        except OSError:
            pass
        raise


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Create a private portfolio-performance-v1 cohort manifest."
    )
    parser.add_argument("--repository", type=Path, required=True)
    parser.add_argument("--contract", type=Path, required=True)
    parser.add_argument("--device-details", type=Path, required=True)
    parser.add_argument("--device-selector")
    parser.add_argument("--profile-app", type=Path, required=True)
    parser.add_argument("--release-app", type=Path, required=True)
    parser.add_argument("--fixture-server-build", required=True)
    parser.add_argument("--fixture-dataset", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--created-at")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    try:
        output = resolve_private_output(args.repository, args.output)
        manifest = build_manifest(args)
        write_manifest(output, manifest)
    except (ManifestError, OSError, subprocess.CalledProcessError) as error:
        print(f"Cohort manifest generation failed: {error}", file=os.sys.stderr)
        return 1
    print(output)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
