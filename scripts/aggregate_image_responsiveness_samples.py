#!/usr/bin/env python3

import argparse
import json
import math
import re
import statistics
from pathlib import Path


RESPONSIVENESS_METRICS_BY_SCREEN = {
    "trainer-home": (
        "scenario_images_terminal_ms",
        "hitch_ms_per_s",
        "origin_request_count",
        "image_task_count",
        "image_materialization_total_ms",
    ),
    "trainee-home": (
        "scenario_images_terminal_ms",
        "hitch_ms_per_s",
        "origin_request_count",
        "image_task_count",
        "image_materialization_total_ms",
    ),
}
SEMANTIC_METRICS_BY_SCREEN = {
    "trainer-home": (
        "action_to_image_success_terminal_ms",
        "action_to_view_presented_ms",
        "trainer_domain_action_to_ready_ms",
        "trainer_domain_action_to_view_presented_ms",
        "origin_response_bytes",
        "trainer_domain_api_origin_request_count",
        "trainer_domain_api_response_bytes",
    ),
    "trainee-home": (
        "action_to_image_success_terminal_ms",
        "action_to_view_presented_ms",
        "origin_response_bytes",
    ),
}
SAMPLE_DIRECTORY = re.compile(r"^([A-D])-(\d{2})$")
COHORT_ID = re.compile(
    r"^(trainer-home|trainee-home)-responsiveness-(pilot|formal)-\d{8}-\d{6}$"
)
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


def validate_metrics(
    sample,
    screen,
    cache_state,
    require_semantic_metrics=False,
):
    metrics = RESPONSIVENESS_METRICS_BY_SCREEN.get(screen)
    if metrics is None:
        return [f"unsupported metric screen: {screen}"]
    if require_semantic_metrics:
        metrics += SEMANTIC_METRICS_BY_SCREEN[screen]
    errors = []
    for metric in metrics:
        value = sample.get(metric)
        if (
            metric == "hitch_ms_per_s"
            and cache_state == "cold"
            and metric in sample
            and value is None
        ):
            continue
        if (
            isinstance(value, bool)
            or not isinstance(value, (int, float))
            or not math.isfinite(value)
            or value < 0
        ):
            errors.append(f"{metric} must be a finite non-negative number")
    return errors


def summarize(values):
    median = statistics.median(values)
    deviations = [abs(value - median) for value in values]
    return {
        "count": len(values),
        "min": min(values),
        "p50": median,
        "max": max(values),
        "mad": statistics.median(deviations),
    }


def source_identity_fields(samples, expected_label_variants):
    if expected_label_variants == {
        "A": "cache-bypass",
        "B": "cache-enabled",
    }:
        return PORTFOLIO_SOURCE_IDENTITY_FIELDS
    if all(
        isinstance(sample.get("source"), dict)
        and isinstance(sample["source"].get("fixtureManifest"), str)
        and sample["source"]["fixtureManifest"].strip()
        for sample in samples
    ):
        return LEGACY_SOURCE_IDENTITY_FIELDS
    return PORTFOLIO_SOURCE_IDENTITY_FIELDS


def shared_source_identity(samples, expected_label_variants):
    identities = []
    fields = source_identity_fields(samples, expected_label_variants)
    for sample in samples:
        source = sample.get("source")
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


def aggregate(
    base_dir: Path,
    expected_per_group: int | None = None,
    expected_variants: tuple[str, ...] | None = None,
    expected_screen: str | None = None,
    expected_label_variants: dict[str, str] | None = None,
    expected_cohort_id: str | None = None,
    expected_sequence: tuple[str, ...] | None = None,
) -> dict:
    samples = []
    invalid = []
    identity_errors = []

    strict_identity = expected_per_group is not None
    if strict_identity and (
        not expected_label_variants
        or expected_cohort_id is None
        or expected_sequence is None
    ):
        identity_errors.append(
            "sealed aggregation requires label mapping, cohort ID, and execution sequence"
        )

    if strict_identity and expected_label_variants:
        allowed_mappings = [
            {"A": "cache-bypass", "B": "cache-enabled"},
        ]
        if expected_screen == "trainer-home":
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
            identity_errors.append(
                "label/variant mapping does not match the frozen screen contract"
            )
        canonical_labels = (
            ("A", "B")
            if set(expected_label_variants) == {"A", "B"}
            else ("C", "D")
            if "D" in expected_label_variants
            else ("C",)
        )
        if tuple(expected_label_variants) != canonical_labels:
            identity_errors.append(
                "label/variant mapping order does not match the frozen screen contract"
            )
        cohort_match = (
            COHORT_ID.fullmatch(expected_cohort_id)
            if expected_cohort_id is not None
            else None
        )
        expected_mode = "pilot" if expected_per_group == 1 else "formal"
        if (
            cohort_match is None
            or cohort_match.group(1) != expected_screen
            or cohort_match.group(2) != expected_mode
        ):
            identity_errors.append("cohort ID does not match the frozen runner schema")
        frozen_sequence = frozen_execution_sequence(
            canonical_labels,
            expected_per_group,
        )
        if expected_sequence != frozen_sequence:
            identity_errors.append("execution sequence does not match the frozen cohort order")
        expected_directories = {
            f"{label}-{index:02d}"
            for label in canonical_labels
            for index in range(1, expected_per_group + 1)
        }
        actual_directories = {
            path.name
            for path in base_dir.iterdir()
            if path.is_dir()
        }
        if actual_directories != expected_directories:
            identity_errors.append("sample directories do not match the expected label cohort")
        paths = [
            base_dir / directory / filename
            for directory in sorted(expected_directories)
            for filename in ("cold.json", "warm.json")
        ]
    else:
        paths = sorted(
            path
            for path in base_dir.glob("*/*.json")
            if path.name in {"cold.json", "warm.json"}
        )

    directory_run_ids = {}
    accepted_positions = {}
    for path in paths:
        if not path.is_file():
            identity_errors.append(f"missing expected summary: {path.relative_to(base_dir)}")
            continue
        sample = json.loads(path.read_text())
        directory_match = SAMPLE_DIRECTORY.fullmatch(path.parent.name)
        expected_cache_state = "cold" if path.name == "cold.json" else "same-session-warm"
        run_id = sample.get("run_id")
        provenance_path = path.parent / "provenance-private.json"
        if expected_label_variants:
            if directory_match is None:
                identity_errors.append(f"invalid sample directory: {path.parent.name}")
            else:
                label = directory_match.group(1)
                if sample.get("variant") != expected_label_variants.get(label):
                    identity_errors.append(
                        f"variant does not match label {label}: {path.relative_to(base_dir)}"
                    )
        if expected_screen is not None and sample.get("screen") != expected_screen:
            identity_errors.append(f"screen mismatch: {path.relative_to(base_dir)}")
        if sample.get("cache_state") != expected_cache_state:
            identity_errors.append(f"cache state mismatch: {path.relative_to(base_dir)}")
        if not isinstance(run_id, str) or not run_id.strip():
            identity_errors.append(f"missing run_id: {path.relative_to(base_dir)}")
        else:
            previous = directory_run_ids.setdefault(path.parent.name, run_id)
            if previous != run_id:
                identity_errors.append(
                    f"cold and warm summaries use different run_id: {path.parent.name}"
                )
            if expected_cohort_id is not None and directory_match is not None:
                label = directory_match.group(1)
                match = re.fullmatch(
                    rf"{re.escape(expected_cohort_id)}-p(\d{{2}})-"
                    rf"{label.lower()}-a(\d{{2}})",
                    run_id,
                )
                if match is None:
                    identity_errors.append(
                        f"run_id does not match cohort, position, and label: "
                        f"{path.relative_to(base_dir)}"
                    )
                elif provenance_path.is_file():
                    try:
                        provenance = json.loads(provenance_path.read_text())
                    except json.JSONDecodeError:
                        identity_errors.append(
                            f"invalid private provenance: {path.parent.name}"
                        )
                    else:
                        position = int(match.group(1))
                        attempt = int(match.group(2))
                        if attempt < 1:
                            identity_errors.append(
                                f"run_id attempt must be positive: {path.parent.name}"
                            )
                        if provenance.get("sequence_position") != position:
                            identity_errors.append(
                                f"provenance position mismatch: {path.parent.name}"
                            )
                        if provenance.get("attempt") != attempt:
                            identity_errors.append(
                                f"provenance attempt mismatch: {path.parent.name}"
                            )
                        if (
                            expected_sequence is None
                            or position < 1
                            or position > len(expected_sequence)
                            or expected_sequence[position - 1] != label
                        ):
                            identity_errors.append(
                                f"label does not match sequence position: {path.parent.name}"
                            )
                        elif int(directory_match.group(2)) != expected_sequence[:position].count(label):
                            identity_errors.append(
                                f"label acceptance ordinal mismatch: {path.parent.name}"
                            )
                        previous_label = accepted_positions.setdefault(position, label)
                        if previous_label != label:
                            identity_errors.append(
                                f"duplicate sequence position: {position}"
                            )
                else:
                    identity_errors.append(
                        f"missing private provenance: {path.parent.name}"
                    )
        if sample.get("valid") is True:
            require_semantic_metrics = expected_label_variants == {
                "A": "cache-bypass",
                "B": "cache-enabled",
            } and sample.get("cache_state") == "same-session-warm"
            metric_errors = validate_metrics(
                sample,
                sample.get("screen"),
                sample.get("cache_state"),
                require_semantic_metrics,
            )
            if metric_errors:
                identity_errors.extend(
                    f"{path.relative_to(base_dir)}: {error}"
                    for error in metric_errors
                )
                invalid.append({
                    "sample": str(path.relative_to(base_dir)),
                    "reasons": metric_errors,
                })
            else:
                samples.append(sample)
        else:
            invalid.append({
                "sample": str(path.relative_to(base_dir)),
                "reasons": sample.get("invalid_reasons", []),
            })

    grouped = {}
    for sample in samples:
        key = (sample["variant"], sample["cache_state"])
        grouped.setdefault(key, []).append(sample)

    groups = []
    for (variant, cache_state), members in sorted(grouped.items()):
        metrics = RESPONSIVENESS_METRICS_BY_SCREEN[members[0]["screen"]]
        if cache_state == "cold":
            metrics = tuple(
                metric for metric in metrics
                if metric != "hitch_ms_per_s"
            )
        if expected_label_variants == {
            "A": "cache-bypass",
            "B": "cache-enabled",
        } and cache_state == "same-session-warm":
            metrics += SEMANTIC_METRICS_BY_SCREEN[members[0]["screen"]]
        groups.append({
            "variant": variant,
            "cache_state": cache_state,
            "valid_sample_count": len(members),
            "metrics": {
                metric: summarize([member.get(metric) for member in members])
                for metric in metrics
            },
        })

    screens = {sample["screen"] for sample in samples}
    result = {
        "aggregate_kind": "image-responsiveness-cohort",
        "schema_version": 1,
        "screen": next(iter(screens)) if len(screens) == 1 else None,
        "valid_sample_count": len(samples),
        "invalid_sample_count": len(invalid),
        "invalid_samples": invalid,
        "identity_errors": identity_errors,
        "groups": groups,
    }
    try:
        result["source_identity"] = shared_source_identity(
            samples,
            expected_label_variants,
        )
    except ValueError as error:
        if strict_identity:
            identity_errors.append(str(error))
    if expected_per_group is None:
        result["complete"] = not identity_errors
        return result

    required_cache_states = {"cold", "same-session-warm"}
    result["expected_per_group"] = expected_per_group
    result["expected_variants"] = list(expected_variants or ())
    result["cohort_mode"] = "pilot" if expected_per_group == 1 else "formal"
    result["cohort_id"] = expected_cohort_id

    expected_group_keys = {
        (variant, cache_state)
        for variant in (expected_variants or ())
        for cache_state in required_cache_states
    }
    actual_group_keys = {
        (group["variant"], group["cache_state"])
        for group in groups
    }
    run_ids = list(directory_run_ids.values())
    expected_positions = set(range(1, len(expected_sequence or ()) + 1))
    if expected_label_variants and set(accepted_positions) == expected_positions:
        accepted_sequence = tuple(
            accepted_positions[position]
            for position in sorted(accepted_positions)
        )
        result["confirmation_order"] = confirmation_order(
            accepted_sequence,
            canonical_labels,
        )
    result["complete"] = (
        not identity_errors
        and bool(expected_variants)
        and len(expected_variants) == len(set(expected_variants))
        and expected_screen is not None
        and expected_label_variants is not None
        and expected_cohort_id is not None
        and expected_sequence is not None
        and "source_identity" in result
        and tuple(expected_label_variants.values()) == tuple(expected_variants)
        and actual_group_keys == expected_group_keys
        and len(run_ids) == len(set(run_ids))
        and set(accepted_positions) == expected_positions
        and all(
            group["valid_sample_count"] == expected_per_group
            for group in groups
        )
    )
    return result


def frozen_execution_sequence(
    labels: tuple[str, ...],
    expected_per_group: int,
) -> tuple[str, ...]:
    if len(labels) == 1:
        return (
            (labels[0],) * expected_per_group
            if expected_per_group in {1, 5}
            else ()
        )
    if len(labels) != 2:
        return ()
    baseline, candidate = labels
    if expected_per_group == 1:
        return (baseline, candidate)
    if expected_per_group == 6:
        pattern = "ABBABAABABBA"
        return tuple(baseline if token == "A" else candidate for token in pattern)
    if expected_per_group in {10, 15}:
        pattern = "ABBABAABABBAABABBABAABBABAABAB"
        length = expected_per_group * 2
        return tuple(
            baseline if token == "A" else candidate
            for token in pattern[:length]
        )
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


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--base-dir", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--expected-per-group", type=int)
    parser.add_argument("--expected-variant", action="append", dest="expected_variants")
    parser.add_argument("--expected-screen", choices=("trainer-home", "trainee-home"))
    parser.add_argument("--expected-cohort-id")
    parser.add_argument(
        "--expected-sequence-label",
        action="append",
        dest="expected_sequence",
        choices=("A", "B", "C", "D"),
    )
    parser.add_argument(
        "--expected-label-variant",
        action="append",
        dest="expected_label_variants",
        metavar="LABEL=VARIANT",
    )
    args = parser.parse_args()

    expected_variants = (
        tuple(args.expected_variants)
        if args.expected_variants is not None
        else None
    )
    expected_label_variants = None
    if args.expected_label_variants is not None:
        expected_label_variants = {}
        for value in args.expected_label_variants:
            label, separator, variant = value.partition("=")
            if separator != "=" or label not in {"A", "B", "C", "D"} or not variant:
                parser.error(f"invalid --expected-label-variant: {value}")
            if label in expected_label_variants:
                parser.error(f"duplicate expected label: {label}")
            expected_label_variants[label] = variant

    result = aggregate(
        args.base_dir,
        args.expected_per_group,
        expected_variants,
        args.expected_screen,
        expected_label_variants,
        args.expected_cohort_id,
        tuple(args.expected_sequence) if args.expected_sequence is not None else None,
    )

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({
        "screen": result["screen"],
        "valid_sample_count": result["valid_sample_count"],
        "groups": len(result["groups"]),
        "complete": result["complete"],
    }, ensure_ascii=False))
    return 0 if result["complete"] else 2


if __name__ == "__main__":
    raise SystemExit(main())
