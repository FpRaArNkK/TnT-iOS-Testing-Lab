#!/usr/bin/env python3

from __future__ import annotations

import copy
import importlib.util
import json
import subprocess
import tempfile
import unittest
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


class EvaluatorFixture:
    def __init__(self, root: Path) -> None:
        self.public = root / "public"
        self.private = root / "private"
        self.release = root / "TnT"
        self.public.mkdir()
        self.private.mkdir()
        self.release.write_text("release executable fixture\n", encoding="utf-8")

        provenance = {
            "schemaVersion": 1,
            "appCommit": APP_COMMIT,
            "serverBuild": SERVER_COMMIT,
            "fixtureManifest": DIGEST,
            "profileExecutableDigest": EXECUTABLE_DIGEST,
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
            aggregate = {
                "schemaVersion": 1,
                "screen": scenario,
                "sealed": True,
                "executionOrder": evaluator.EXECUTION_ORDER,
                "samples": samples,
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

    def run(self) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [
                "python3",
                str(EVALUATOR_PATH),
                "--artifact-dir",
                str(self.public),
                "--publication-evidence-dir",
                str(self.private),
                "--release-binary",
                str(self.release),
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

    def test_public_private_path_leak_fails(self) -> None:
        path = self.fixture.public / "my-page-reentry.json"
        value = json.loads(path.read_text(encoding="utf-8"))
        value["source"]["note"] = "/Users/example/run.trace"
        write_json(path, value)
        self.assert_fails("private value leaked")

    def test_release_measurement_symbol_fails(self) -> None:
        self.fixture.release.write_text(
            "TNT_SCREEN_CACHE_PERFORMANCE\n",
            encoding="utf-8",
        )
        self.assert_fails("leaked into Release")

    def test_contract_change_fails(self) -> None:
        path = self.fixture.public / "contract.json"
        value = copy.deepcopy(evaluator.expected_contract())
        value["sampling"]["validSamplesPerVariantAndScenario"] = 4
        write_json(path, value)
        self.assert_fails("frozen experiment contract mismatch")


if __name__ == "__main__":
    unittest.main()
