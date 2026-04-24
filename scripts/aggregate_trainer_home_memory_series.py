#!/usr/bin/env python3

import argparse
import json
import math
import re
import statistics
from pathlib import Path


MIB = 1024 * 1024
COHORT_ID = re.compile(
    r"^(trainer-home|trainee-home)-memory-(pilot|formal)-\d{8}-\d{6}$"
)
MEMORY_METRICS_BY_SCREEN = {
    "trainer-home": {
        "terminal_growth_bytes": False,
        "idle_growth_bytes": False,
        "terminal_ols_slope_bytes_per_reentry": False,
        "idle_ols_slope_bytes_per_reentry": False,
        "terminal_peak_bytes": True,
        "idle_peak_bytes": True,
        "peak_physical_footprint_bytes": True,
    },
    "trainee-home": {
        "terminal_growth_bytes": False,
        "idle_growth_bytes": False,
        "terminal_ols_slope_bytes_per_reentry": False,
        "idle_ols_slope_bytes_per_reentry": False,
        "terminal_peak_bytes": True,
        "idle_peak_bytes": True,
        "peak_physical_footprint_bytes": True,
    },
}
COMMON_SOURCE_IDENTITY_FIELDS = (
    "appCommit",
    "serverBuild",
    "profileExecutableDigest",
    "buildConfiguration",
    "deviceModel",
    "osVersion",
    "deviceIdentifierDigest",
)
LEGACY_SOURCE_IDENTITY_FIELDS = (
    *COMMON_SOURCE_IDENTITY_FIELDS[:2],
    "fixtureManifest",
    *COMMON_SOURCE_IDENTITY_FIELDS[2:],
)
PORTFOLIO_SOURCE_IDENTITY_FIELDS = (
    *COMMON_SOURCE_IDENTITY_FIELDS[:2],
    "fixtureDatasetSha256",
    *COMMON_SOURCE_IDENTITY_FIELDS[2:],
)


def median(values):
    return statistics.median(values)


def mad(values):
    center = median(values)
    return median([abs(value - center) for value in values])


def parse_label_variants(values):
    mappings = {}
    for value in values:
        label, separator, variant = value.partition("=")
        if separator != "=" or label not in {"A", "B", "C", "D"} or not variant:
            raise ValueError(f"invalid label/variant mapping: {value}")
        if label in mappings:
            raise ValueError(f"duplicate expected label: {label}")
        mappings[label] = variant
    return mappings


def default_label_variants(base: Path, screen: str):
    if screen == "trainer-home":
        return {"A": "historical-baseline", "B": "existing-candidate"}
    if any(base.glob("D-*/summary.json")):
        return {"C": "current-baseline", "D": "new-candidate"}
    return {"C": "current-baseline"}


def validate_metrics(result, screen):
    metrics = MEMORY_METRICS_BY_SCREEN.get(screen)
    if metrics is None:
        raise ValueError(f"unsupported metric screen: {screen}")
    for metric, must_be_non_negative in metrics.items():
        value = result.get(metric)
        if (
            isinstance(value, bool)
            or not isinstance(value, (int, float))
            or not math.isfinite(value)
            or (must_be_non_negative and value < 0)
        ):
            constraint = (
                "a finite non-negative number"
                if must_be_non_negative
                else "a finite number"
            )
            raise ValueError(f"{metric} must be {constraint}")


def source_identity_fields(results, expected_label_variants):
    if expected_label_variants == {
        "A": "cache-bypass",
        "B": "cache-enabled",
    }:
        return PORTFOLIO_SOURCE_IDENTITY_FIELDS
    if all(
        isinstance(result.get("source"), dict)
        and isinstance(result["source"].get("fixtureManifest"), str)
        and result["source"]["fixtureManifest"].strip()
        for result in results
    ):
        return LEGACY_SOURCE_IDENTITY_FIELDS
    return PORTFOLIO_SOURCE_IDENTITY_FIELDS


def shared_source_identity(results, expected_label_variants):
    identities = []
    fields = source_identity_fields(results, expected_label_variants)
    for result in results:
        source = result.get("source")
        if not isinstance(source, dict):
            raise ValueError("sample source identity is missing")
        identity = {}
        for field in fields:
            value = source.get(field)
            if not isinstance(value, str) or not value.strip():
                raise ValueError(f"sample source identity is missing {field}")
            identity[field] = value
        if identity["buildConfiguration"] != "Profile":
            raise ValueError("sample source identity is not a Profile build")
        identities.append(identity)
    if not identities or any(identity != identities[0] for identity in identities[1:]):
        raise ValueError("sample source identities do not match")
    return identities[0]


def load_variant(
    base: Path,
    label: str,
    expected_variant: str,
    expected_count: int,
    expected_screen: str,
):
    paths = [
        base / f"{label}-{index:02d}" / "summary.json"
        for index in range(1, expected_count + 1)
    ]
    if any(not path.is_file() for path in paths):
        found = len(list(base.glob(f"{label}-*/summary.json")))
        raise ValueError(f"expected {expected_count} valid {label} summaries, found {found}")
    results = [json.loads(path.read_text()) for path in paths]
    if any(not result.get("valid") for result in results):
        raise ValueError(f"invalid {label} summary included")
    if any(result.get("screen") != expected_screen for result in results):
        raise ValueError(f"unexpected screen in {label} summaries")
    if any(result.get("variant") != expected_variant for result in results):
        raise ValueError(f"unexpected variant in {label} summaries")
    if any(
        result.get("terminal_sample_count") != 7
        or result.get("idle_sample_count") != 7
        for result in results
    ):
        raise ValueError(f"unexpected memory series length in {label} summaries")
    for result in results:
        validate_metrics(result, expected_screen)
    run_ids = [result.get("run_id") for result in results]
    if any(not isinstance(run_id, str) or not run_id.strip() for run_id in run_ids):
        raise ValueError(f"missing run_id in {label} summaries")
    return results


def summarize(results):
    metrics = {
        "terminal_growth_bytes": [item["terminal_growth_bytes"] for item in results],
        "idle_growth_bytes": [item["idle_growth_bytes"] for item in results],
        "terminal_slope_bytes_per_reentry": [item["terminal_ols_slope_bytes_per_reentry"] for item in results],
        "idle_slope_bytes_per_reentry": [item["idle_ols_slope_bytes_per_reentry"] for item in results],
        "terminal_peak_bytes": [item["terminal_peak_bytes"] for item in results],
        "idle_peak_bytes": [item["idle_peak_bytes"] for item in results],
        "cumulative_peak_bytes": [item["peak_physical_footprint_bytes"] for item in results],
    }
    return {name: {"values": values, "median": median(values), "mad": mad(values)} for name, values in metrics.items()}


def aggregate_comparison(
    base: Path,
    expected_count: int,
    screen: str,
    baseline_label: str,
    candidate_label: str,
    expected_label_variants: dict[str, str],
):
    baseline = summarize(load_variant(
        base,
        baseline_label,
        expected_label_variants[baseline_label],
        expected_count,
        screen,
    ))
    candidate = summarize(load_variant(
        base,
        candidate_label,
        expected_label_variants[candidate_label],
        expected_count,
        screen,
    ))
    noise_budget = max(
        baseline["idle_growth_bytes"]["median"] + 3 * baseline["idle_growth_bytes"]["mad"],
        3 * MIB,
    )
    peak_increase = candidate["cumulative_peak_bytes"]["median"] - baseline["cumulative_peak_bytes"]["median"]
    peak_budget = max(10 * MIB, baseline["cumulative_peak_bytes"]["median"] * 0.15)
    checks = {
        "candidate_idle_growth_within_noise": candidate["idle_growth_bytes"]["median"] <= noise_budget,
        "candidate_idle_slope_within_noise": candidate["idle_slope_bytes_per_reentry"]["median"] <= noise_budget / 6,
        "candidate_peak_increase_within_guardrail": peak_increase < peak_budget,
    }
    return {
        "aggregate_kind": "image-memory-cohort",
        "schema_version": 1,
        "screen": screen,
        "status": "adopt" if all(checks.values()) else "reject-guardrail",
        "checks": checks,
        "identity_errors": [],
        "memory_series_length": 6,
        "samples_per_series": 7,
        "baseline": baseline,
        "candidate": candidate,
        "guardrails": {
            "idle_growth_noise_budget_bytes": noise_budget,
            "idle_slope_budget_bytes_per_reentry": noise_budget / 6,
            "cumulative_peak_increase_bytes": peak_increase,
            "cumulative_peak_increase_budget_bytes": peak_budget,
        },
    }


def aggregate_trainee(
    base: Path,
    expected_count: int,
    expected_label_variants: dict[str, str],
):
    if "D" in expected_label_variants:
        return aggregate_comparison(
            base,
            expected_count,
            screen="trainee-home",
            baseline_label="C",
            candidate_label="D",
            expected_label_variants=expected_label_variants,
        )
    return {
        "aggregate_kind": "image-memory-cohort",
        "schema_version": 1,
        "screen": "trainee-home",
        "status": "screening-complete",
        "identity_errors": [],
        "memory_series_length": 6,
        "samples_per_series": 7,
        "baseline": summarize(load_variant(
            base,
            "C",
            expected_label_variants["C"],
            expected_count,
            "trainee-home",
        )),
    }


def aggregate(
    base: Path,
    expected_count: int = 5,
    screen: str = "trainer-home",
    expected_label_variants: dict[str, str] | None = None,
    expected_cohort_id: str | None = None,
    expected_sequence: tuple[str, ...] | None = None,
):
    expected_label_variants = expected_label_variants or default_label_variants(base, screen)
    allowed_mappings = [
        {"A": "cache-bypass", "B": "cache-enabled"},
    ]
    if screen == "trainer-home":
        allowed_mappings.append({
            "A": "historical-baseline",
            "B": "existing-candidate",
        })
    else:
        allowed_mappings.extend([
            {"C": "current-baseline"},
            {"C": "current-baseline", "D": "new-candidate"},
        ])
    if expected_label_variants not in allowed_mappings:
        raise ValueError("label/variant mapping does not match the frozen screen contract")
    canonical_labels = (
        ("A", "B")
        if set(expected_label_variants) == {"A", "B"}
        else (("C", "D") if "D" in expected_label_variants else ("C",))
    )
    if tuple(expected_label_variants) != canonical_labels:
        raise ValueError(
            "label/variant mapping order does not match the frozen screen contract"
        )
    cohort_match = (
        COHORT_ID.fullmatch(expected_cohort_id)
        if expected_cohort_id is not None
        else None
    )
    expected_mode = "pilot" if expected_count == 1 else "formal"
    if (
        cohort_match is None
        or cohort_match.group(1) != screen
        or cohort_match.group(2) != expected_mode
    ):
        raise ValueError("cohort ID does not match the frozen runner schema")
    frozen_sequence = frozen_execution_sequence(
        canonical_labels,
        expected_count,
    )
    if expected_sequence != frozen_sequence:
        raise ValueError("execution sequence does not match the frozen cohort order")
    expected_directories = {
        f"{label}-{index:02d}"
        for label in canonical_labels
        for index in range(1, expected_count + 1)
    }
    actual_directories = {path.name for path in base.iterdir() if path.is_dir()}
    if actual_directories != expected_directories:
        raise ValueError("sample directories do not match the expected label cohort")

    accepted_positions = {}
    run_ids = []
    summaries = []
    for directory in sorted(expected_directories):
        label = directory[0]
        summary = json.loads((base / directory / "summary.json").read_text())
        summaries.append(summary)
        run_id = summary.get("run_id")
        match = (
            re.fullmatch(
                rf"{re.escape(expected_cohort_id)}-p(\d{{2}})-"
                rf"{label.lower()}-a(\d{{2}})",
                run_id,
            )
            if isinstance(run_id, str)
            else None
        )
        if match is None:
            raise ValueError(
                f"run_id does not match cohort, position, and label: {directory}"
            )
        provenance_path = base / directory / "provenance-private.json"
        if not provenance_path.is_file():
            raise ValueError(f"missing private provenance: {directory}")
        provenance = json.loads(provenance_path.read_text())
        position = int(match.group(1))
        attempt = int(match.group(2))
        if attempt < 1:
            raise ValueError(f"run_id attempt must be positive: {directory}")
        if provenance.get("sequence_position") != position:
            raise ValueError(f"provenance position mismatch: {directory}")
        if provenance.get("attempt") != attempt:
            raise ValueError(f"provenance attempt mismatch: {directory}")
        if (
            position < 1
            or position > len(expected_sequence)
            or expected_sequence[position - 1] != label
        ):
            raise ValueError(f"label does not match sequence position: {directory}")
        if int(directory[2:]) != expected_sequence[:position].count(label):
            raise ValueError(f"label acceptance ordinal mismatch: {directory}")
        if position in accepted_positions:
            raise ValueError(f"duplicate sequence position: {position}")
        accepted_positions[position] = label
        run_ids.append(run_id)
    if set(accepted_positions) != set(range(1, len(expected_sequence) + 1)):
        raise ValueError("accepted samples do not cover the frozen execution sequence")
    if len(run_ids) != len(set(run_ids)):
        raise ValueError("duplicate run_id across memory summaries")

    if set(expected_label_variants) == {"A", "B"}:
        report = aggregate_comparison(
            base,
            expected_count,
            screen=screen,
            baseline_label="A",
            candidate_label="B",
            expected_label_variants=expected_label_variants,
        )
    elif screen == "trainee-home":
        report = aggregate_trainee(base, expected_count, expected_label_variants)
    else:
        raise ValueError(f"unsupported screen: {screen}")

    report["confirmation_order"] = confirmation_order(
        tuple(accepted_positions[position] for position in sorted(accepted_positions)),
        canonical_labels,
    )
    report["samples_per_variant"] = expected_count
    report["cohort_mode"] = expected_mode
    report["cohort_id"] = expected_cohort_id
    report["label_variants"] = expected_label_variants
    report["source_identity"] = shared_source_identity(
        summaries,
        expected_label_variants,
    )
    return report


def frozen_execution_sequence(
    labels: tuple[str, ...],
    expected_count: int,
) -> tuple[str, ...]:
    if len(labels) == 1:
        return (labels[0],) * expected_count if expected_count in {1, 5} else ()
    if len(labels) != 2:
        return ()
    baseline, candidate = labels
    if expected_count == 1:
        return (baseline, candidate)
    if expected_count == 5:
        pattern = "ABBABAABAB"
        return tuple(baseline if token == "A" else candidate for token in pattern)
    return ()


def confirmation_order(
    sequence: tuple[str, ...],
    labels: tuple[str, ...],
) -> list[str]:
    normalized = {
        label: ("A" if index == 0 else "B")
        for index, label in enumerate(labels)
    }
    tokens = "".join(normalized[label] for label in sequence)
    return [tokens[index:index + 4] for index in range(0, len(tokens), 4)]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--base-dir", type=Path, required=True)
    parser.add_argument("--valid-per-variant", type=int, default=5)
    parser.add_argument("--screen", choices=("trainer-home", "trainee-home"), default="trainer-home")
    parser.add_argument("--expected-cohort-id", required=True)
    parser.add_argument(
        "--expected-sequence-label",
        action="append",
        required=True,
        dest="expected_sequence",
        choices=("A", "B", "C", "D"),
    )
    parser.add_argument(
        "--expected-label-variant",
        action="append",
        default=[],
        metavar="LABEL=VARIANT",
    )
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    try:
        expected_label_variants = (
            parse_label_variants(args.expected_label_variant)
            if args.expected_label_variant
            else None
        )
        report = aggregate(
            args.base_dir,
            args.valid_per_variant,
            args.screen,
            expected_label_variants,
            args.expected_cohort_id,
            tuple(args.expected_sequence),
        )
    except (KeyError, ValueError, json.JSONDecodeError) as error:
        print(json.dumps({"complete": False, "error": str(error)}, ensure_ascii=False))
        return 1
    serialized = json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    if args.output:
        args.output.write_text(serialized)
    print(serialized, end="")
    return 0 if report["status"] in {"adopt", "screening-complete"} else 2


if __name__ == "__main__":
    raise SystemExit(main())
