#!/usr/bin/env python3

from __future__ import annotations

import copy
import importlib.util
import json
import plistlib
import struct
import subprocess
import tempfile
import unittest
import zipfile
from pathlib import Path
from typing import Any


SCRIPT_DIR = Path(__file__).resolve().parent
EVALUATOR_PATH = SCRIPT_DIR / "evaluate_two_screen_cache_performance.py"
SPEC = importlib.util.spec_from_file_location("two_screen_evaluator", EVALUATOR_PATH)
assert SPEC is not None and SPEC.loader is not None
evaluator = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(evaluator)

APP_COMMIT = "a" * 40
SERVER_COMMIT = "b" * 40
DIGEST = "sha256:" + ("c" * 64)
EXECUTABLE_DIGEST = "sha256:" + ("d" * 64)


def write_json(path: Path, value: Any) -> None:
    path.write_text(
        json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )


def make_sample(
    scenario: str,
    variant: str,
    index: int,
) -> dict[str, Any]:
    spec = evaluator.SCENARIOS[scenario]
    bypass = variant == "cache-bypass"
    primary = 420 + index * 7 if bypass else 235 + index * 5
    if scenario == "diet-reentry":
        spans = {
            "diet_home_reentry": primary * 0.6,
            "diet_detail_open": primary * 0.4,
            "diet_journey_active": primary,
        }
    else:
        spans = {"my_page_reentry": primary}
    return {
        "runId": f"{scenario}-{variant}-{index}",
        "variant": variant,
        "valid": True,
        "invalidReason": None,
        "spansMs": spans,
        "apiRoutes": spec["bypassAPIRoutes"] if bypass else [],
        "apiResponseBytes": 4_096 * len(spec["bypassAPIRoutes"]) if bypass else 0,
        "imageOriginCount": 1 if bypass else 0,
        "imageResponseBytes": 16_384 if bypass else 0,
        "repositoryOutcomes": (
            ["miss"] * spec["enabledFreshHitCount"]
            if bypass
            else ["fresh_hit"] * spec["enabledFreshHitCount"]
        ),
        "imageSource": "network" if bypass else "memory",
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
    header = struct.pack(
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
    code_signature = struct.pack(
        "<IIII",
        0x1D,
        16,
        header_size + command_bytes,
        len(signature),
    )
    return header + build_version + code_signature + signature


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


class EvaluatorFixture:
    def __init__(self, root: Path) -> None:
        self.public = root / "public"
        self.private = root / "private"
        self.raw = root / "raw"
        self.release = root / "TnT.app" / "TnT"
        self.receipt = root / "regression-receipt.json"
        self.public.mkdir()
        self.private.mkdir()
        self.raw.mkdir()
        self.release.parent.mkdir()
        self.release.write_bytes(make_ios_executable_fixture())
        with (self.release.parent / "Info.plist").open("wb") as handle:
            plistlib.dump(
                {
                    "CFBundleExecutable": self.release.name,
                    "TNTSourceCommit": APP_COMMIT,
                },
                handle,
            )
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
        write_json(
            self.receipt,
            {
                "schemaVersion": 1,
                "appCommit": APP_COMMIT,
                "passed": True,
                "commands": receipt_commands,
            },
        )

        provenance = {
            "schemaVersion": 1,
            "appCommit": APP_COMMIT,
            "serverBuild": SERVER_COMMIT,
            "fixtureManifest": DIGEST,
            "profileExecutableDigest": EXECUTABLE_DIGEST,
            "releaseExecutableDigest": evaluator.sha256_file(self.release),
            "regressionReceiptDigest": evaluator.sha256_file(self.receipt),
            "buildConfiguration": "Profile",
            "cleanWorktreeVerified": True,
            "sameProfileExecutable": True,
            "deviceModel": "iPhone fixture",
            "osVersion": "iOS fixture",
            "sourceAttestation": "clean-head-profile-executable",
        }
        write_json(self.private / "provenance-private.json", provenance)
        write_json(
            self.private / "cohort-private.json",
            {
                "schemaVersion": 1,
                "contractId": evaluator.CONTRACT_ID,
                "sealed": True,
                "totalValidSamples": 20,
                "invalidSamples": [],
            },
        )

        private_aggregates: dict[str, dict[str, Any]] = {}
        for scenario in evaluator.SCENARIOS:
            samples = [
                make_sample(scenario, variant, index)
                for index, variant in enumerate(evaluator.EXECUTION_ORDER)
            ]
            sample_evidence = []
            for index, sample in enumerate(samples):
                accepted = self.raw / scenario / f"{index + 1:02d}"
                accepted.mkdir(parents=True)
                trace_package = (
                    root
                    / "trace-packages"
                    / scenario
                    / f"{index + 1:02d}.trace"
                )
                trace_package.mkdir(parents=True)
                (trace_package / "trace.store").write_bytes(
                    f"trace-{sample['runId']}".encode()
                )
                trace = accepted / "recording.trace.zip"
                metadata = accepted / "metadata.json"
                server_metrics = accepted / "server-metrics.json"
                archive_trace_package(trace_package, trace)
                write_json(
                    accepted / "sample.json",
                    sample,
                )
                write_json(
                    metadata,
                    {
                        "screen": scenario,
                        "variant": evaluator.EXECUTION_ORDER[index],
                        "runId": sample["runId"],
                        "serverBuild": SERVER_COMMIT,
                        "fixtureVersion": "two-surface-image-performance-v1",
                        "fixtureManifest": DIGEST,
                    },
                )
                write_json(
                    server_metrics,
                    {
                        "runId": sample["runId"],
                        "buildSha": SERVER_COMMIT,
                        "fixtureVersion": "two-surface-image-performance-v1",
                        "manifestId": DIGEST,
                        "requests": [],
                    },
                )
                evidence = {
                    "runId": sample["runId"],
                    "sequencePosition": index + 1,
                    "attempt": 1,
                    "traceDigest": evaluator.sha256_file(trace),
                    "metadataDigest": evaluator.sha256_file(metadata),
                    "serverMetricsDigest": evaluator.sha256_file(server_metrics),
                    "sampleDigest": evaluator.sha256_json(sample),
                    "extractorDigest": evaluator.sha256_file(
                        SCRIPT_DIR
                        / "extract_two_screen_cache_performance_trace.py"
                    ),
                }
                sample_evidence.append(evidence)
                write_json(
                    accepted / "provenance-private.json",
                    {
                        "schemaVersion": 1,
                        "tracePathLocal": str(trace),
                        **evidence,
                    },
                )
            aggregate = {
                "schemaVersion": 1,
                "screen": scenario,
                "sealed": True,
                "executionOrder": evaluator.EXECUTION_ORDER,
                "samples": samples,
                "sampleEvidence": sample_evidence,
            }
            private_aggregates[scenario] = aggregate
            write_json(
                self.private / f"{scenario}-aggregate-private.json",
                aggregate,
            )

        write_json(self.public / "contract.json", evaluator.expected_contract())
        for scenario, aggregate in private_aggregates.items():
            write_json(
                self.public / f"{scenario}.json",
                evaluator.expected_public_screen(
                    scenario,
                    aggregate,
                    provenance,
                    invalid_count=0,
                ),
            )
        write_json(
            self.public / "closeout.json",
            {
                "schemaVersion": 1,
                "sealed": True,
                "contractId": evaluator.CONTRACT_ID,
                "verdict": "PASSED",
                "screenVerdicts": {
                    "diet-reentry": "PASSED",
                    "my-page-reentry": "PASSED",
                },
                "requestEliminationVerified": True,
                "latencyClaimBoundary": "observed-cohort-only",
                "releaseCleanlinessPassed": True,
                "regressionTestsPassed": True,
                "privacyAuditPassed": True,
                "publicationRequiresUserReview": True,
                "appCommit": APP_COMMIT,
            },
        )
        (self.public / "README.md").write_text(
            "# Two-screen cache performance\n\n"
            f"Contract: `{evaluator.CONTRACT_ID}`\n\n"
            "동일한 Profile 실행 파일에서 cache bypass 대비 cache enabled를 비교합니다.\n",
            encoding="utf-8",
        )

    def replace_first_trace_archive(self, entries: dict[str, bytes]) -> None:
        trace = self.raw / "diet-reentry" / "01" / "recording.trace.zip"
        with zipfile.ZipFile(trace, "w", zipfile.ZIP_DEFLATED) as archive:
            for name, content in entries.items():
                archive.writestr(name, content)
        digest = evaluator.sha256_file(trace)
        raw_provenance_path = (
            self.raw / "diet-reentry" / "01" / "provenance-private.json"
        )
        raw_provenance = json.loads(
            raw_provenance_path.read_text(encoding="utf-8")
        )
        raw_provenance["traceDigest"] = digest
        write_json(raw_provenance_path, raw_provenance)
        aggregate_path = self.private / "diet-reentry-aggregate-private.json"
        aggregate = json.loads(aggregate_path.read_text(encoding="utf-8"))
        aggregate["sampleEvidence"][0]["traceDigest"] = digest
        write_json(aggregate_path, aggregate)

    def run(self, *extra_args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [
                "python3",
                str(EVALUATOR_PATH),
                "--artifact-dir",
                str(self.public),
                "--publication-evidence-dir",
                str(self.private),
                "--raw-evidence-dir",
                str(self.raw),
                "--release-binary",
                str(self.release),
                "--regression-receipt",
                str(self.receipt),
                "--expected-app-commit",
                APP_COMMIT,
                *extra_args,
            ],
            capture_output=True,
            text=True,
        )


class TwoScreenCachePerformanceEvaluatorTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory(
            prefix="two-screen-cache-evaluator."
        )
        self.fixture = EvaluatorFixture(Path(self.temporary.name))

    def tearDown(self) -> None:
        self.temporary.cleanup()

    def assert_fails(self, expected_message: str) -> None:
        result = self.fixture.run()
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn(expected_message, result.stderr)

    def test_complete_fixture_passes(self) -> None:
        result = self.fixture.run()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("PASS two-screen-cache-performance", result.stdout)

    def test_pending_closeout_requires_explicit_review_boundary(self) -> None:
        closeout = self.fixture.public / "closeout.json"
        write_json(
            closeout,
            evaluator.expected_closeout(APP_COMMIT, passed=False),
        )

        blocked = self.fixture.run()
        self.assertNotEqual(blocked.returncode, 0)
        self.assertIn("closeout is pending", blocked.stderr)

        verified = self.fixture.run("--allow-pending-closeout")
        self.assertEqual(verified.returncode, 0, verified.stderr)
        self.assertIn("closeout remains PENDING", verified.stdout)
        self.assertEqual(
            json.loads(closeout.read_text(encoding="utf-8"))["verdict"],
            "PENDING",
        )

    def test_enabled_origin_request_fails(self) -> None:
        path = self.fixture.private / "diet-reentry-aggregate-private.json"
        value = json.loads(path.read_text(encoding="utf-8"))
        enabled = next(
            sample
            for sample in value["samples"]
            if sample["variant"] == "cache-enabled"
        )
        enabled["apiRoutes"] = ["/trainees/diets/:dietId"]
        write_json(path, value)
        self.assert_fails("apiRoutes must be empty")

    def test_bypass_api_route_order_is_not_semantic(self) -> None:
        sample = make_sample("diet-reentry", "cache-bypass", 0)
        sample["apiRoutes"] = list(reversed(sample["apiRoutes"]))

        evaluator.validate_sample(
            sample,
            "diet-reentry",
            "cache-bypass",
            0,
        )

    def test_bypass_api_route_multiplicity_still_fails(self) -> None:
        sample = make_sample("diet-reentry", "cache-bypass", 0)
        sample["apiRoutes"] = [
            sample["apiRoutes"][0],
            sample["apiRoutes"][0],
            sample["apiRoutes"][2],
        ]

        with self.assertRaisesRegex(
            evaluator.EvaluationError,
            "bypass route contract",
        ):
            evaluator.validate_sample(
                sample,
                "diet-reentry",
                "cache-bypass",
                0,
            )

    def test_missing_view_presented_marker_fails(self) -> None:
        path = self.fixture.private / "my-page-reentry-aggregate-private.json"
        value = json.loads(path.read_text(encoding="utf-8"))
        value["samples"][0]["viewPresentedMarkerCount"] = 0
        write_json(path, value)
        self.assert_fails("exactly one viewPresented marker")

    def test_public_aggregate_tampering_fails(self) -> None:
        path = self.fixture.public / "diet-reentry.json"
        value = json.loads(path.read_text(encoding="utf-8"))
        value["comparison"]["primarySpanP50DeltaMs"] = -999
        write_json(path, value)
        self.assert_fails("does not match sealed private evidence")

    def test_private_sample_tampering_breaks_evidence_digest(self) -> None:
        path = self.fixture.private / "my-page-reentry-aggregate-private.json"
        value = json.loads(path.read_text(encoding="utf-8"))
        value["samples"][0]["spansMs"]["my_page_reentry"] += 1
        write_json(path, value)
        self.assert_fails("sample evidence digest mismatch")

    def test_public_private_path_leak_fails(self) -> None:
        path = self.fixture.public / "my-page-reentry.json"
        value = json.loads(path.read_text(encoding="utf-8"))
        value["source"]["note"] = "/Users/example/run.trace"
        write_json(path, value)
        self.assert_fails("private value leaked")

    def test_release_measurement_symbol_fails(self) -> None:
        self.fixture.release.write_bytes(
            make_ios_executable_fixture() + b"TNT_SCREEN_CACHE_PERFORMANCE\n"
        )
        self.assert_fails("leaked into Release")

    def test_non_macho_release_file_fails(self) -> None:
        self.fixture.release.write_text("plain text\n", encoding="utf-8")
        self.assert_fails("must be a Mach-O binary")

    def test_truncated_macho_release_file_fails(self) -> None:
        self.fixture.release.write_bytes(b"\xcf\xfa\xed\xfe")
        self.assert_fails("invalid Mach-O slice")

    def test_public_bearer_token_fails(self) -> None:
        path = self.fixture.public / "README.md"
        path.write_text(
            path.read_text(encoding="utf-8")
            + "\nAuthorization=Bearer super-secret-token\n",
            encoding="utf-8",
        )
        self.assert_fails("private value leaked")

    def test_failed_regression_receipt_fails(self) -> None:
        value = json.loads(self.fixture.receipt.read_text(encoding="utf-8"))
        value["passed"] = False
        write_json(self.fixture.receipt, value)
        self.assert_fails("regression receipt must report passed")

    def test_regression_receipt_output_tampering_fails(self) -> None:
        value = json.loads(self.fixture.receipt.read_text(encoding="utf-8"))
        output = Path(value["commands"][0]["outputPathLocal"])
        output.write_text("changed output\n", encoding="utf-8")
        self.assert_fails("regression receipt output digest mismatch")

    def test_regression_receipt_rejects_unrelated_command(self) -> None:
        value = json.loads(self.fixture.receipt.read_text(encoding="utf-8"))
        value["commands"][0]["command"] = "fixture presentation-profile-tests"
        write_json(self.fixture.receipt, value)
        self.assert_fails("regression receipt command contract mismatch")

    def test_raw_trace_tampering_fails(self) -> None:
        trace = (
            self.fixture.raw
            / "diet-reentry"
            / "01"
            / "recording.trace.zip"
        )
        trace.write_bytes(b"tampered trace")
        self.assert_fails("raw trace archive is invalid")

    def test_trace_archive_rejects_root_file_named_trace(self) -> None:
        self.fixture.replace_first_trace_archive(
            {"fake.trace": b"not a directory package"}
        )
        self.assert_fails("root must be a directory package")

    def test_trace_archive_rejects_only_empty_files(self) -> None:
        self.fixture.replace_first_trace_archive(
            {"fake.trace/empty.store": b""}
        )
        self.assert_fails("contains no nonempty files")

    def test_contract_change_fails(self) -> None:
        path = self.fixture.public / "contract.json"
        value = copy.deepcopy(evaluator.expected_contract())
        value["sampling"]["validSamplesPerVariantAndScenario"] = 4
        write_json(path, value)
        self.assert_fails("frozen experiment contract mismatch")


if __name__ == "__main__":
    unittest.main()
