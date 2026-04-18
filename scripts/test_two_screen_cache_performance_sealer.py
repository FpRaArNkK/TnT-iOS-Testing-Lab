#!/usr/bin/env python3

from __future__ import annotations

import json
import plistlib
import struct
import subprocess
import tempfile
import unittest
import zipfile
from pathlib import Path

import evaluate_two_screen_cache_performance as evaluator
import seal_two_screen_cache_performance as sealer


def sample(screen: str, variant: str, index: int) -> dict:
    spec = evaluator.SCENARIOS[screen]
    return {
        "runId": f"{screen}-{variant}-{index}",
        "variant": variant,
        "valid": True,
        "invalidReason": None,
        "spansMs": {
            span: float(100 + index)
            for span in spec["requiredSpans"]
        },
        "apiRoutes": spec["bypassAPIRoutes"] if variant == "cache-bypass" else [],
        "apiResponseBytes": 300 if variant == "cache-bypass" else 0,
        "imageOriginCount": 1 if variant == "cache-bypass" else 0,
        "imageResponseBytes": 200 if variant == "cache-bypass" else 0,
        "repositoryOutcomes": [
            "miss" if variant == "cache-bypass" else "fresh_hit"
        ] * spec["enabledFreshHitCount"],
        "imageSource": "network" if variant == "cache-bypass" else "memory",
        "beginMarkerCount": 1,
        "viewPresentedMarkerCount": 1,
        "domainReadyBeforeViewPresented": True,
        "imageSuccessBeforeViewPresented": True,
        "traceIdentityMatched": True,
        "serverIdentityMatched": True,
        "thermalState": "nominal",
    }


def make_ios_executable_fixture() -> bytes:
    build_version = struct.pack(
        "<IIIIII",
        0x32,
        24,
        2,
        0x001A0000,
        0x001A0000,
        0,
    )
    header_size = 32
    command_bytes = len(build_version) + 16
    signature = b"test-signature"
    return (
        struct.pack(
            "<IIIIIIII",
            0xFEEDFACF,
            0x0100000C,
            0,
            2,
            2,
            command_bytes,
            0,
            0,
        )
        + build_version
        + struct.pack(
            "<IIII",
            0x1D,
            16,
            header_size + command_bytes,
            len(signature),
        )
        + signature
    )


def regression_command(name: str) -> str:
    return {
        "presentation-profile-tests": (
            "mise exec -- tuist test PresentationPerformanceTests --path TnT "
            "--configuration Profile --test-targets "
            "PresentationPerformanceTests/ScreenUseCasePerformanceMeasurementTests"
        ),
        "python-tooling-tests": (
            "PYTHONPATH=scripts python3 -m unittest "
            "scripts/test_two_screen_cache_performance_trace.py "
            "scripts/test_two_screen_cache_performance_evaluator.py "
            "scripts/test_two_screen_cache_performance_sealer.py"
        ),
        "profile-build": (
            "mise exec -- tuist build --path TnT --configuration Profile"
        ),
        "release-build": (
            "mise exec -- tuist build --path TnT --configuration Release"
        ),
    }[name]


def archive_trace_package(package: Path, destination: Path) -> None:
    with zipfile.ZipFile(destination, "w", zipfile.ZIP_DEFLATED) as archive:
        for source in sorted(package.rglob("*")):
            if source.is_file():
                archive.write(
                    source,
                    Path(package.name) / source.relative_to(package),
                )


class SealTwoScreenCachePerformanceTests(unittest.TestCase):
    def test_sealed_outputs_pass_declared_evaluator(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            valid = root / "valid"
            public = root / "public"
            evidence = root / "evidence"
            invalid = root / "invalid.json"
            invalid.write_text("[]\n", encoding="utf-8")
            for screen in evaluator.SCENARIOS:
                for index, variant in enumerate(evaluator.EXECUTION_ORDER, start=1):
                    destination = valid / screen / f"{index:02d}"
                    destination.mkdir(parents=True)
                    sample_value = sample(screen, variant, index)
                    (destination / "sample.json").write_text(
                        json.dumps(sample_value),
                        encoding="utf-8",
                    )
                    metadata = destination / "metadata.json"
                    server_metrics = destination / "server-metrics.json"
                    trace_package = (
                        root
                        / "trace-packages"
                        / screen
                        / f"{index:02d}.trace"
                    )
                    trace_package.mkdir(parents=True)
                    (trace_package / "trace.store").write_bytes(b"trace fixture")
                    trace = destination / "recording.trace.zip"
                    metadata.write_text(
                        json.dumps({
                            "screen": screen,
                            "variant": variant,
                            "runId": sample_value["runId"],
                            "serverBuild": "b" * 40,
                            "fixtureVersion": "two-surface-image-performance-v1",
                            "fixtureManifest": "sha256:" + "c" * 64,
                        }),
                        encoding="utf-8",
                    )
                    server_metrics.write_text(
                        json.dumps({
                            "runId": sample_value["runId"],
                            "buildSha": "b" * 40,
                            "fixtureVersion": "two-surface-image-performance-v1",
                            "manifestId": "sha256:" + "c" * 64,
                            "requests": [],
                        }),
                        encoding="utf-8",
                    )
                    archive_trace_package(trace_package, trace)
                    extractor = Path(__file__).with_name(
                        "extract_two_screen_cache_performance_trace.py"
                    )
                    (destination / "provenance-private.json").write_text(
                        json.dumps({
                            "schemaVersion": 1,
                            "runId": sample_value["runId"],
                            "sequencePosition": index,
                            "attempt": 1,
                            "tracePathLocal": str(trace),
                            "traceDigest": evaluator.sha256_file(trace),
                            "metadataDigest": evaluator.sha256_file(metadata),
                            "serverMetricsDigest": evaluator.sha256_file(server_metrics),
                            "sampleDigest": evaluator.sha256_json(sample_value),
                            "extractorDigest": evaluator.sha256_file(extractor),
                        }),
                        encoding="utf-8",
                    )
            provenance = {
                "schemaVersion": 1,
                "appCommit": "a" * 40,
                "serverBuild": "b" * 40,
                "fixtureManifest": "sha256:" + "c" * 64,
                "profileExecutableDigest": "sha256:" + "d" * 64,
                "releaseExecutableDigest": "",
                "regressionReceiptDigest": "",
                "buildConfiguration": "Profile",
                "cleanWorktreeVerified": True,
                "sameProfileExecutable": True,
                "deviceModel": "iPhone",
                "osVersion": "iOS 26.0",
                "sourceAttestation": "Synthetic test fixture",
            }
            release = root / "TnT.app" / "TnT"
            release.parent.mkdir()
            release.write_bytes(make_ios_executable_fixture())
            with (release.parent / "Info.plist").open("wb") as handle:
                plistlib.dump(
                    {
                        "CFBundleExecutable": release.name,
                        "TNTSourceCommit": "a" * 40,
                    },
                    handle,
                )
            receipt = root / "regression-receipt.json"
            receipt_commands = []
            for name in [
                "presentation-profile-tests",
                "python-tooling-tests",
                "profile-build",
                "release-build",
            ]:
                output = root / f"{name}.log"
                output.write_text(f"fixture output for {name}\n", encoding="utf-8")
                receipt_commands.append({
                    "name": name,
                    "command": regression_command(name),
                    "exitCode": 0,
                    "outputPathLocal": str(output),
                    "outputDigest": evaluator.sha256_file(output),
                })
            receipt.write_text(
                json.dumps({
                    "schemaVersion": 1,
                    "appCommit": "a" * 40,
                    "passed": True,
                    "commands": receipt_commands,
                }),
                encoding="utf-8",
            )
            provenance["releaseExecutableDigest"] = evaluator.sha256_file(release)
            provenance["regressionReceiptDigest"] = evaluator.sha256_file(receipt)
            sealer.seal(valid, invalid, public, evidence, provenance)
            self.assertIn(
                "공개 closeout은 사용자 검토 전까지 PENDING",
                (public / "README.md").read_text(encoding="utf-8"),
            )

            result = subprocess.run(
                [
                    "python3",
                    str(Path(__file__).with_name(
                        "evaluate_two_screen_cache_performance.py"
                    )),
                    "--artifact-dir",
                    str(public),
                    "--publication-evidence-dir",
                    str(evidence),
                    "--raw-evidence-dir",
                    str(valid),
                    "--release-binary",
                    str(release),
                    "--regression-receipt",
                    str(receipt),
                    "--expected-app-commit",
                    "a" * 40,
                    "--finalize-closeout",
                ],
                capture_output=True,
                text=True,
            )

            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("PASS two-screen-cache-performance", result.stdout)


if __name__ == "__main__":
    unittest.main()
