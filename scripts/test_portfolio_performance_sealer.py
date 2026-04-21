#!/usr/bin/env python3

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import evaluate_portfolio_performance_checkpoint as checkpoint_evaluator
import seal_portfolio_performance_evidence as sealer


APP_COMMIT = "a" * 40
SERVER_BUILD = "b" * 40
PROFILE_DIGEST = "sha256:" + "c" * 64
RELEASE_DIGEST = "sha256:" + "d" * 64
DATASET_DIGEST = "sha256:" + "e" * 64
COHORT_ID = "portfolio-performance-v1-fixture"


def source_identity() -> dict:
    return {
        "appCommit": APP_COMMIT,
        "serverBuild": SERVER_BUILD,
        "fixtureDatasetSha256": DATASET_DIGEST,
        "profileExecutableDigest": PROFILE_DIGEST,
        "buildConfiguration": "Profile",
        "deviceModel": "iPhone 13 Pro",
        "osVersion": "iOS 26.5.2",
        "deviceIdentifierDigest": "sha256:" + "f" * 64,
    }


class PortfolioPerformanceSealerTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.root = Path(self.temporary_directory.name)
        self.repository = self.root / "repo"
        self.private = self.root / "private"
        self.orchestration = self.private / "formal"
        self.public = self.repository / "Artifacts" / "PortfolioPerformanceV1"
        self.repository.mkdir()
        self.orchestration.mkdir(parents=True)
        self.contract = self.root / "contract.json"
        self.contract_value = self.make_contract()
        self.contract.write_text(json.dumps(self.contract_value))
        self.cohort = self.private / "cohort.json"
        self.cohort_value = {
            "contractId": "portfolio-performance-v1",
            "contractVersion": "1.2.0",
            "cohortId": COHORT_ID,
            "fixedFields": {
                "deviceAnonymousId": "sha256:" + "f" * 64,
                "deviceModel": "iPhone 13 Pro",
                "iosVersion": "iOS 26.5.2",
                "appCommit": APP_COMMIT,
                "profileExecutableSha256": PROFILE_DIGEST,
                "releaseExecutableSha256": RELEASE_DIGEST,
                "fixtureServerBuild": SERVER_BUILD,
                "fixtureDatasetSha256": DATASET_DIGEST,
            },
        }
        self.cohort.write_text(json.dumps(self.cohort_value))
        self.make_responsiveness_fixture()
        self.make_memory_fixture()
        (self.orchestration / "orchestration-private.json").write_text(json.dumps({
            "contractId": "portfolio-performance-v1",
            "phase": "all",
            "mode": "formal",
            "completed": True,
            "repositoryCommit": APP_COMMIT,
            "cohortId": COHORT_ID,
            "cohortManifestSha256": sealer.sha256_file(self.cohort),
        }))

    def tearDown(self) -> None:
        self.temporary_directory.cleanup()

    @staticmethod
    def make_contract() -> dict:
        scenarios = {}
        values = (
            ("trainer-home-domain", "S1", "trainer-home", "action_to_domain_ready_ms"),
            (
                "trainer-home-profile-image",
                "S2",
                "trainer-home",
                "action_to_image_success_terminal_ms",
            ),
            (
                "trainee-home-diet-image",
                "S3",
                "trainee-home",
                "action_to_image_success_terminal_ms",
            ),
            ("diet-reentry", "S4", "diet", "action_to_view_presented_ms"),
            ("my-page-reentry", "S5", "my-page", "action_to_view_presented_ms"),
        )
        for scenario, scenario_id, screen, metric in values:
            scenarios[scenario] = {
                "scenarioId": scenario_id,
                "screen": screen,
                "primaryMetric": metric,
            }
        return {
            "contractId": "portfolio-performance-v1",
            "contractVersion": "1.2.0",
            "frozen": True,
            "scenarios": scenarios,
            "publication": {
                "publicFiles": [
                    "README.md",
                    "contract.json",
                    "manifest.json",
                    "trainer-home-domain.json",
                    "trainer-home-image.json",
                    "trainee-home-image.json",
                    "diet-reentry.json",
                    "my-page-reentry.json",
                    "closeout.json",
                ],
                "forbiddenPublicFields": [
                    "ipAddress",
                    "udid",
                    "appleTeamId",
                    "account",
                    "token",
                    "signingValue",
                    "localPath",
                    "tailscaleAddress",
                ],
            },
        }

    def image_sample(
        self,
        screen: str,
        variant: str,
        index: int,
    ) -> dict:
        bypass = variant == "cache-bypass"
        image_count = 6 if screen == "trainer-home" else 3
        base = 400 if bypass else 180
        return {
            "valid": True,
            "screen": screen,
            "variant": variant,
            "trainer_domain_action_to_ready_ms": base + index,
            "action_to_image_success_terminal_ms": base + 20 + index,
            "action_to_view_presented_ms": base + 40 + index,
            "trainer_domain_api_origin_request_count": 1 if bypass else 0,
            "trainer_domain_api_response_bytes": 500 if bypass else 0,
            "origin_request_count": image_count if bypass else 0,
            "origin_response_bytes": image_count * 100 if bypass else 0,
        }

    def screen_sample(
        self,
        scenario: str,
        variant: str,
        index: int,
    ) -> dict:
        bypass = variant == "cache-bypass"
        routes = (
            [
                "/trainees/lessons/calendar",
                "/trainees/calendar/:date",
                "/trainees/diets/:dietId",
            ]
            if scenario == "diet-reentry" and bypass
            else ["/members"]
            if bypass
            else []
        )
        base = 500 if bypass else 200
        return {
            "valid": True,
            "variant": variant,
            "actionToViewPresentedMs": base + index,
            "apiRoutes": routes,
            "apiResponseBytes": len(routes) * 250,
            "imageOriginCount": 1 if bypass else 0,
            "imageResponseBytes": 100 if bypass else 0,
            "source": source_identity(),
        }

    def make_responsiveness_fixture(self) -> None:
        for screen in ("trainer-home", "trainee-home"):
            child = self.orchestration / f"{screen}-responsiveness"
            (child / "valid").mkdir(parents=True)
            samples = []
            for label, variant in (("A", "cache-bypass"), ("B", "cache-enabled")):
                for index in range(1, 11):
                    directory = child / "valid" / f"{label}-{index:02d}"
                    directory.mkdir()
                    sample = self.image_sample(screen, variant, index)
                    (directory / "warm.json").write_text(json.dumps(sample))
                    samples.append(sample)
            (child / "aggregate.json").write_text(json.dumps({
                "complete": True,
                "expected_per_group": 10,
                "expected_variants": ["cache-bypass", "cache-enabled"],
                "source_identity": source_identity(),
            }))
            (child / "checkpoints").mkdir()
            scenarios = (
                (
                    "trainer-home-domain",
                    "trainer-home-profile-image",
                )
                if screen == "trainer-home"
                else ("trainee-home-diet-image",)
            )
            for scenario in scenarios:
                value = checkpoint_evaluator.evaluate(scenario, samples, "target")
                self.assertTrue(value["targetStopConditionsPass"])
                (child / "checkpoints" / f"{scenario}-target.json").write_text(
                    json.dumps(value)
                )

        child = self.orchestration / "two-screen-responsiveness"
        for scenario in ("diet-reentry", "my-page-reentry"):
            samples = []
            for position in range(1, 21):
                variant = (
                    "cache-bypass"
                    if position in {1, 4, 6, 7, 9, 12, 13, 15, 18, 20}
                    else "cache-enabled"
                )
                sample = self.screen_sample(scenario, variant, position)
                directory = child / "valid" / scenario / f"{position:02d}"
                directory.mkdir(parents=True)
                (directory / "sample.json").write_text(json.dumps(sample))
                samples.append(sample)
            (child / "checkpoints").mkdir(exist_ok=True)
            value = checkpoint_evaluator.evaluate(scenario, samples, "target")
            self.assertTrue(value["targetStopConditionsPass"])
            (child / "checkpoints" / f"{scenario}-target.json").write_text(
                json.dumps(value)
            )

    def make_memory_fixture(self) -> None:
        metric_names = (
            "terminal_growth_bytes",
            "idle_growth_bytes",
            "terminal_slope_bytes_per_reentry",
            "idle_slope_bytes_per_reentry",
            "terminal_peak_bytes",
            "idle_peak_bytes",
            "cumulative_peak_bytes",
        )
        for screen in ("trainer-home", "trainee-home"):
            child = self.orchestration / f"{screen}-memory"
            child.mkdir()
            baseline = {
                name: {"values": [100] * 5, "median": 100, "mad": 0}
                for name in metric_names
            }
            candidate = {
                name: {"values": [90] * 5, "median": 90, "mad": 0}
                for name in metric_names
            }
            (child / "aggregate.json").write_text(json.dumps({
                "status": "adopt",
                "checks": {
                    "candidate_idle_growth_within_noise": True,
                    "candidate_idle_slope_within_noise": True,
                    "candidate_peak_increase_within_guardrail": True,
                },
                "guardrails": {
                    "idle_growth_noise_budget_bytes": 3 * 1024 * 1024,
                    "idle_slope_budget_bytes_per_reentry": 512 * 1024,
                    "cumulative_peak_increase_bytes": -10,
                    "cumulative_peak_increase_budget_bytes": 10 * 1024 * 1024,
                },
                "samples_per_variant": 5,
                "memory_series_length": 6,
                "baseline": baseline,
                "candidate": candidate,
                "source_identity": source_identity(),
            }))

    def seal(self) -> None:
        sealer.seal(
            self.repository,
            self.contract,
            self.cohort,
            self.orchestration,
            self.public,
            self.private,
            RELEASE_DIGEST,
            "sha256:" + "1" * 64,
        )

    def test_seals_exact_public_package_and_private_manifest(self) -> None:
        self.seal()

        self.assertEqual(
            {path.name for path in self.public.iterdir()},
            set(self.contract_value["publication"]["publicFiles"]),
        )
        closeout = json.loads((self.public / "closeout.json").read_text())
        self.assertEqual(closeout["evidenceVerdict"], "PASSED")
        trainer = json.loads(
            (self.public / "trainer-home-domain.json").read_text()
        )
        self.assertEqual(trainer["sampling"]["validPerVariant"], 10)
        self.assertTrue(trainer["origin"]["contractPasses"])
        serialized = "".join(
            path.read_text() for path in self.public.iterdir()
        )
        self.assertNotIn("runId", serialized)
        self.assertNotIn(str(self.private), serialized)
        private_manifest = json.loads(
            (self.private / "sha256-manifest.json").read_text()
        )
        self.assertGreater(private_manifest["fileCount"], 0)

    def test_rejects_checkpoint_that_no_longer_matches_samples(self) -> None:
        path = (
            self.orchestration
            / "trainer-home-responsiveness"
            / "checkpoints"
            / "trainer-home-domain-target.json"
        )
        value = json.loads(path.read_text())
        value["effectMs"] += 1
        path.write_text(json.dumps(value))

        with self.assertRaisesRegex(
            sealer.SealError,
            "checkpoint does not match",
        ):
            self.seal()

    def test_rejects_two_screen_sample_from_another_cohort(self) -> None:
        path = (
            self.orchestration
            / "two-screen-responsiveness"
            / "valid"
            / "diet-reentry"
            / "01"
            / "sample.json"
        )
        value = json.loads(path.read_text())
        value["source"]["fixtureDatasetSha256"] = "sha256:" + "0" * 64
        path.write_text(json.dumps(value))

        with self.assertRaisesRegex(
            sealer.SealError,
            "source identity does not match",
        ):
            self.seal()


if __name__ == "__main__":
    unittest.main()
