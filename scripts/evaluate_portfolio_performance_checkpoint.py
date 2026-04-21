#!/usr/bin/env python3

from __future__ import annotations

import argparse
from collections import Counter
import json
import math
import statistics
from pathlib import Path
from typing import Any


VARIANTS = ("cache-bypass", "cache-enabled")
CHECKPOINT_SAMPLE_COUNT = {
    "minimum": 5,
    "target": 10,
    "maximum": 15,
}
SCENARIOS = {
    "trainer-home-domain": {
        "primaryMetric": "trainer_domain_action_to_ready_ms",
        "originKind": "trainer-domain-api",
        "originCounts": {
            "cache-bypass": 1,
            "cache-enabled": 0,
        },
    },
    "trainer-home-profile-image": {
        "primaryMetric": "action_to_image_success_terminal_ms",
        "originKind": "image",
        "originCounts": {
            "cache-bypass": 6,
            "cache-enabled": 0,
        },
    },
    "trainee-home-diet-image": {
        "primaryMetric": "action_to_image_success_terminal_ms",
        "originKind": "image",
        "originCounts": {
            "cache-bypass": 3,
            "cache-enabled": 0,
        },
    },
    "diet-reentry": {
        "primaryMetric": "actionToViewPresentedMs",
        "originKind": "screen",
        "originCounts": {
            "cache-bypass": 1,
            "cache-enabled": 0,
        },
        "apiRoutes": {
            "cache-bypass": (
                "/trainees/lessons/calendar",
                "/trainees/calendar/:date",
                "/trainees/diets/:dietId",
            ),
            "cache-enabled": (),
        },
    },
    "my-page-reentry": {
        "primaryMetric": "actionToViewPresentedMs",
        "originKind": "screen",
        "originCounts": {
            "cache-bypass": 1,
            "cache-enabled": 0,
        },
        "apiRoutes": {
            "cache-bypass": ("/members",),
            "cache-enabled": (),
        },
    },
}


def finite_nonnegative(value: Any) -> bool:
    return (
        not isinstance(value, bool)
        and isinstance(value, (int, float))
        and math.isfinite(value)
        and value >= 0
    )


def summarize(values: list[float]) -> dict[str, float | int]:
    p50 = statistics.median(values)
    mad = statistics.median(abs(value - p50) for value in values)
    relative_dispersion = (
        0.0 if p50 == 0 and mad == 0 else math.inf if p50 == 0 else 1.4826 * mad / p50
    )
    return {
        "count": len(values),
        "p50": p50,
        "mad": mad,
        "relativeRobustDispersion": relative_dispersion,
        "min": min(values),
        "max": max(values),
    }


def origin_contract_passes(
    scenario: str,
    variant: str,
    sample: dict[str, Any],
) -> bool:
    spec = SCENARIOS[scenario]
    expected_count = spec["originCounts"][variant]
    if spec["originKind"] == "trainer-domain-api":
        return sample.get("trainer_domain_api_origin_request_count") == expected_count
    if spec["originKind"] == "image":
        return sample.get("origin_request_count") == expected_count
    return (
        sample.get("imageOriginCount") == expected_count
        and Counter(sample.get("apiRoutes", []))
        == Counter(spec["apiRoutes"][variant])
    )


def evaluate(
    scenario: str,
    samples: list[dict[str, Any]],
    checkpoint: str,
) -> dict[str, Any]:
    spec = SCENARIOS[scenario]
    expected_per_variant = CHECKPOINT_SAMPLE_COUNT[checkpoint]
    errors: list[str] = []
    grouped: dict[str, list[dict[str, Any]]] = {
        variant: [] for variant in VARIANTS
    }
    for index, sample in enumerate(samples):
        variant = sample.get("variant")
        if variant not in grouped:
            errors.append(f"sample {index + 1} has an unsupported variant")
            continue
        if sample.get("valid") is not True:
            errors.append(f"sample {index + 1} is invalid")
            continue
        primary = sample.get(spec["primaryMetric"])
        if not finite_nonnegative(primary):
            errors.append(f"sample {index + 1} has an invalid primary metric")
            continue
        grouped[variant].append(sample)

    for variant in VARIANTS:
        if len(grouped[variant]) != expected_per_variant:
            errors.append(
                f"{variant} sample count is {len(grouped[variant])}, "
                f"expected {expected_per_variant}"
            )

    request_failures = {
        variant: sum(
            not origin_contract_passes(scenario, variant, sample)
            for sample in grouped[variant]
        )
        for variant in VARIANTS
    }
    request_contract_passes = (
        not errors
        and all(count == 0 for count in request_failures.values())
    )

    summaries = {}
    if not errors:
        summaries = {
            variant: summarize([
                float(sample[spec["primaryMetric"]])
                for sample in grouped[variant]
            ])
            for variant in VARIANTS
        }
    effect_ms = None
    noise_floor_ms = None
    dispersion_passes = False
    absolute_effect_exceeds_noise_floor = False
    if summaries:
        effect_ms = (
            summaries["cache-bypass"]["p50"]
            - summaries["cache-enabled"]["p50"]
        )
        noise_floor_ms = max(
            100.0,
            1.4826
            * max(
                summaries["cache-bypass"]["mad"],
                summaries["cache-enabled"]["mad"],
            ),
        )
        dispersion_passes = all(
            summaries[variant]["relativeRobustDispersion"] <= 0.2
            for variant in VARIANTS
        )
        absolute_effect_exceeds_noise_floor = (
            abs(effect_ms) > noise_floor_ms
        )

    target_stop_conditions_pass = (
        checkpoint != "minimum"
        and not errors
        and request_contract_passes
        and dispersion_passes
        and absolute_effect_exceeds_noise_floor
    )
    should_extend = (
        checkpoint in {"minimum", "target"}
        and not target_stop_conditions_pass
    )

    classification = "PENDING"
    if checkpoint == "target" and target_stop_conditions_pass:
        classification = "IMPROVEMENT" if effect_ms > 0 else "REGRESSION"
    elif checkpoint == "maximum" and not errors:
        if (
            dispersion_passes
            and effect_ms is not None
            and noise_floor_ms is not None
            and effect_ms > noise_floor_ms
        ):
            classification = "IMPROVEMENT"
        elif (
            dispersion_passes
            and effect_ms is not None
            and noise_floor_ms is not None
            and effect_ms < -noise_floor_ms
        ):
            classification = "REGRESSION"
        else:
            classification = "INCONCLUSIVE"

    return {
        "schemaVersion": 1,
        "contractId": "portfolio-performance-v1",
        "scenario": scenario,
        "checkpoint": checkpoint,
        "expectedValidSamplesPerVariant": expected_per_variant,
        "complete": not errors,
        "errors": errors,
        "primaryMetric": spec["primaryMetric"],
        "variants": summaries,
        "requestContractPasses": request_contract_passes,
        "requestFailureCounts": request_failures,
        "dispersionPasses": dispersion_passes,
        "effectMs": effect_ms,
        "noiseFloorMs": noise_floor_ms,
        "absoluteEffectExceedsNoiseFloor": absolute_effect_exceeds_noise_floor,
        "targetStopConditionsPass": target_stop_conditions_pass,
        "shouldExtend": should_extend,
        "latencyClassification": classification,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--scenario", choices=tuple(SCENARIOS), required=True)
    parser.add_argument(
        "--checkpoint",
        choices=tuple(CHECKPOINT_SAMPLE_COUNT),
        required=True,
    )
    parser.add_argument("--sample", type=Path, action="append", required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    samples = [
        json.loads(path.read_text(encoding="utf-8"))
        for path in args.sample
    ]
    result = evaluate(args.scenario, samples, args.checkpoint)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        json.dumps(result, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )
    print(json.dumps({
        "scenario": result["scenario"],
        "checkpoint": result["checkpoint"],
        "complete": result["complete"],
        "shouldExtend": result["shouldExtend"],
        "latencyClassification": result["latencyClassification"],
    }))
    return 0 if result["complete"] else 2


if __name__ == "__main__":
    raise SystemExit(main())
