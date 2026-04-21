#!/usr/bin/env python3

from __future__ import annotations

import importlib.util
from pathlib import Path
import unittest


SCRIPT = Path(__file__).with_name(
    "evaluate_portfolio_performance_checkpoint.py"
)
SPEC = importlib.util.spec_from_file_location(SCRIPT.stem, SCRIPT)
EVALUATOR = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(EVALUATOR)


def image_samples(
    scenario: str,
    bypass_values: list[float],
    enabled_values: list[float],
) -> list[dict]:
    expected_bypass = (
        6 if scenario == "trainer-home-profile-image" else 3
    )
    return [
        {
            "valid": True,
            "variant": variant,
            "action_to_image_success_terminal_ms": value,
            "origin_request_count": (
                expected_bypass if variant == "cache-bypass" else 0
            ),
        }
        for variant, values in (
            ("cache-bypass", bypass_values),
            ("cache-enabled", enabled_values),
        )
        for value in values
    ]


class PortfolioPerformanceCheckpointTests(unittest.TestCase):
    def test_target_checkpoint_stops_for_stable_large_improvement(self):
        result = EVALUATOR.evaluate(
            "trainee-home-diet-image",
            image_samples(
                "trainee-home-diet-image",
                [500, 510, 490, 505, 495, 500, 510, 490, 505, 495],
                [200, 205, 195, 200, 205, 195, 200, 205, 195, 200],
            ),
            "target",
        )

        self.assertTrue(result["complete"])
        self.assertTrue(result["targetStopConditionsPass"])
        self.assertFalse(result["shouldExtend"])
        self.assertEqual(result["latencyClassification"], "IMPROVEMENT")

    def test_target_checkpoint_extends_when_effect_is_inside_noise_floor(self):
        result = EVALUATOR.evaluate(
            "trainer-home-profile-image",
            image_samples(
                "trainer-home-profile-image",
                [300] * 10,
                [240] * 10,
            ),
            "target",
        )

        self.assertTrue(result["complete"])
        self.assertFalse(result["absoluteEffectExceedsNoiseFloor"])
        self.assertTrue(result["shouldExtend"])
        self.assertEqual(result["latencyClassification"], "PENDING")

    def test_maximum_checkpoint_keeps_request_pass_when_latency_inconclusive(self):
        result = EVALUATOR.evaluate(
            "trainer-home-profile-image",
            image_samples(
                "trainer-home-profile-image",
                [300] * 15,
                [240] * 15,
            ),
            "maximum",
        )

        self.assertTrue(result["complete"])
        self.assertTrue(result["requestContractPasses"])
        self.assertFalse(result["shouldExtend"])
        self.assertEqual(result["latencyClassification"], "INCONCLUSIVE")

    def test_origin_request_violation_blocks_target_stop(self):
        samples = image_samples(
            "trainee-home-diet-image",
            [500] * 10,
            [200] * 10,
        )
        samples[-1]["origin_request_count"] = 1

        result = EVALUATOR.evaluate(
            "trainee-home-diet-image",
            samples,
            "target",
        )

        self.assertTrue(result["complete"])
        self.assertFalse(result["requestContractPasses"])
        self.assertEqual(
            result["requestFailureCounts"]["cache-enabled"],
            1,
        )
        self.assertTrue(result["shouldExtend"])

    def test_screen_scenario_requires_exact_api_route_multiset(self):
        samples = []
        for variant, value in (
            ("cache-bypass", 600),
            ("cache-enabled", 200),
        ):
            for _ in range(10):
                samples.append({
                    "valid": True,
                    "variant": variant,
                    "actionToViewPresentedMs": value,
                    "imageOriginCount": (
                        1 if variant == "cache-bypass" else 0
                    ),
                    "apiRoutes": (
                        [
                            "/trainees/lessons/calendar",
                            "/trainees/calendar/:date",
                            "/trainees/diets/:dietId",
                        ]
                        if variant == "cache-bypass"
                        else []
                    ),
                })
        samples[0]["apiRoutes"].append("/unexpected")

        result = EVALUATOR.evaluate(
            "diet-reentry",
            samples,
            "target",
        )

        self.assertFalse(result["requestContractPasses"])
        self.assertEqual(
            result["requestFailureCounts"]["cache-bypass"],
            1,
        )


if __name__ == "__main__":
    unittest.main()
