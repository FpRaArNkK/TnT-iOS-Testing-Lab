#!/usr/bin/env python3

from __future__ import annotations

import json
import subprocess
import tempfile
import unittest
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
                    (destination / "sample.json").write_text(
                        json.dumps(sample(screen, variant, index)),
                        encoding="utf-8",
                    )
            provenance = {
                "schemaVersion": 1,
                "appCommit": "a" * 40,
                "serverBuild": "b" * 40,
                "fixtureManifest": "sha256:" + "c" * 64,
                "profileExecutableDigest": "sha256:" + "d" * 64,
                "buildConfiguration": "Profile",
                "cleanWorktreeVerified": True,
                "sameProfileExecutable": True,
                "deviceModel": "iPhone",
                "osVersion": "iOS 26.0",
                "sourceAttestation": "Synthetic test fixture",
            }
            sealer.seal(valid, invalid, public, evidence, provenance)
            release = root / "release-binary"
            release.write_bytes(b"release binary without profile symbols")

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
                    "--release-binary",
                    str(release),
                ],
                capture_output=True,
                text=True,
            )

            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("PASS two-screen-cache-performance", result.stdout)


if __name__ == "__main__":
    unittest.main()
