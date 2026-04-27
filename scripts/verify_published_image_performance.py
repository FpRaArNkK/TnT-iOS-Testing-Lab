#!/usr/bin/env python3

import argparse
import json
import math
import re
import statistics
from pathlib import Path


RESPONSIVENESS_METRICS = (
    "scenario_images_terminal_ms",
    "hitch_ms_per_s",
    "origin_request_count",
    "image_task_count",
    "image_materialization_total_ms",
)
SOURCE_IDENTITY_FIELDS = (
    "appCommit",
    "serverBuild",
    "fixtureManifest",
    "profileExecutableDigest",
    "buildConfiguration",
    "deviceModel",
    "osVersion",
    "deviceIdentifierDigest",
)
PUBLIC_SOURCE_IDENTITY_FIELDS = tuple(
    field
    for field in SOURCE_IDENTITY_FIELDS
    if field != "deviceIdentifierDigest"
)
RESPONSIVENESS_AGGREGATE_FIELDS = {
    "aggregate_kind",
    "schema_version",
    "screen",
    "valid_sample_count",
    "invalid_sample_count",
    "invalid_samples",
    "identity_errors",
    "groups",
    "source_identity",
    "expected_per_group",
    "expected_variants",
    "cohort_mode",
    "cohort_id",
    "confirmation_order",
    "complete",
}
MEMORY_AGGREGATE_FIELDS = {
    "aggregate_kind",
    "schema_version",
    "screen",
    "status",
    "checks",
    "identity_errors",
    "memory_series_length",
    "samples_per_series",
    "baseline",
    "candidate",
    "guardrails",
    "confirmation_order",
    "samples_per_variant",
    "cohort_mode",
    "cohort_id",
    "label_variants",
    "source_identity",
}
MEMORY_METRICS = {
    "terminal_growth_bytes",
    "idle_growth_bytes",
    "terminal_slope_bytes_per_reentry",
    "idle_slope_bytes_per_reentry",
    "terminal_peak_bytes",
    "idle_peak_bytes",
    "cumulative_peak_bytes",
}


def frozen_rules(contract, screen):
    try:
        screen_contract = contract["screens"][screen]
        sampling = contract["sampling"]
        return {
            "baseline_variant": screen_contract["baselineVariant"],
            "candidate_variant": screen_contract["candidateVariant"],
            "baseline_count": sampling[
                "baselineValidSamplesPerFamilyAndCacheState"
            ][screen],
            "candidate_count": sampling["confirmationSamplesPerVariant"],
            "baseline_variants": screen_contract[
                "baselineResponsivenessVariants"
            ],
            "candidate_variants": screen_contract[
                "confirmationResponsivenessVariants"
            ],
            "baseline_order": screen_contract["baselineResponsivenessOrder"],
            "candidate_order": sampling["confirmationOrder"],
            "memory_count": sampling["memorySeriesCountPerVariant"],
            "memory_reentries": sampling["memoryReentriesPerSeries"],
            "memory_order": sampling["memoryConfirmationOrder"],
            "memory_label_variants": screen_contract["memoryLabelVariants"],
            "primary_metrics": sampling["primaryResponsivenessMetrics"],
        }
    except (KeyError, TypeError):
        raise ValueError("contract is missing frozen publication rules") from None


def read_json(path):
    def reject_nonfinite(value):
        raise ValueError(f"non-finite JSON number is not allowed: {value}")

    value = json.loads(path.read_text(), parse_constant=reject_nonfinite)
    if not isinstance(value, dict):
        raise ValueError("input root must be a JSON object")
    return value


def finite_number(value):
    return (
        not isinstance(value, bool)
        and isinstance(value, (int, float))
        and math.isfinite(value)
    )


def approximately_equal(actual, expected):
    return (
        finite_number(actual)
        and finite_number(expected)
        and math.isclose(actual, expected, rel_tol=1e-12, abs_tol=1e-9)
    )


def primary_metric_passes(name, baseline, candidate):
    required = (
        baseline.get("p50"),
        baseline.get("max"),
        candidate.get("p50"),
        candidate.get("max"),
    )
    if any(not finite_number(value) for value in required):
        return False
    if name == "scenario_images_terminal_ms":
        noise_budget = baseline["p50"] * 0.05
        return (
            candidate["p50"] <= baseline["p50"] * 0.8
            and baseline["p50"] - candidate["p50"] >= 100
            and candidate["max"] <= baseline["max"] + noise_budget
        )
    if name == "origin_request_count":
        return (
            (
                candidate["p50"] == 0
                or candidate["p50"] <= baseline["p50"] * 0.2
            )
            and candidate["max"] <= baseline["max"]
        )
    return False


def lookup_group(aggregate, variant, cache_state):
    matches = [
        group
        for group in aggregate.get("groups", [])
        if group.get("variant") == variant
        and group.get("cache_state") == cache_state
    ]
    return matches[0] if len(matches) == 1 else None


def valid_expected_count(value):
    return isinstance(value, int) and not isinstance(value, bool) and value > 0


def verify_responsiveness_group_set(
    aggregate,
    expected_variants,
    expected_count,
    role,
    errors,
):
    groups = aggregate.get("groups")
    if not isinstance(groups, list):
        errors.append(f"responsiveness {role} group set is missing")
        return
    expected_keys = {
        (variant, cache_state)
        for variant in expected_variants
        for cache_state in ("cold", "same-session-warm")
    }
    actual_keys = [
        (group.get("variant"), group.get("cache_state"))
        for group in groups
        if isinstance(group, dict)
    ]
    if (
        len(actual_keys) != len(groups)
        or len(actual_keys) != len(expected_keys)
        or set(actual_keys) != expected_keys
        or len(actual_keys) != len(set(actual_keys))
        or aggregate.get("valid_sample_count")
        != expected_count * len(expected_keys)
    ):
        errors.append(f"responsiveness {role} group set does not match frozen contract")
    for group in groups:
        if not isinstance(group, dict):
            continue
        if group.get("valid_sample_count") != expected_count:
            errors.append(f"responsiveness {role} group sample count is invalid")
        metrics = group.get("metrics")
        expected_metrics = set(RESPONSIVENESS_METRICS)
        if group.get("cache_state") == "cold":
            expected_metrics.remove("hitch_ms_per_s")
        if (
            not isinstance(metrics, dict)
            or (
                set(metrics) != expected_metrics
                and not (
                    group.get("cache_state") == "cold"
                    and set(metrics) == set(RESPONSIVENESS_METRICS)
                )
            )
        ):
            errors.append(f"responsiveness {role} metric set is invalid")
            continue
        for summary in metrics.values():
            if (
                not isinstance(summary, dict)
                or summary.get("count") != expected_count
                or any(
                    not finite_number(summary.get(field))
                    for field in ("min", "p50", "max", "mad")
                )
                or summary["min"] > summary["p50"]
                or summary["p50"] > summary["max"]
                or summary["mad"] < 0
            ):
                errors.append(
                    f"responsiveness {role} metric summary count or values are invalid"
                )


def verify_responsiveness(
    baseline_aggregate,
    candidate_aggregate,
    public,
    contract,
    errors,
):
    public_candidate = public.get("candidate")
    candidate = public_candidate if isinstance(public_candidate, dict) else {}
    compare_candidate = isinstance(public_candidate, dict)
    baseline = public.get("baseline", {})
    try:
        rules = frozen_rules(contract, public.get("screen"))
    except ValueError:
        errors.append("responsiveness screen has no frozen cohort rule")
        return
    baseline_expected = baseline_aggregate.get("expected_per_group")
    candidate_expected = candidate_aggregate.get("expected_per_group")
    for role, aggregate in (
        ("baseline", baseline_aggregate),
        ("candidate", candidate_aggregate),
    ):
        expected_cohort = re.compile(
            rf"^{re.escape(public.get('screen', ''))}-responsiveness-formal-"
            r"\d{8}-\d{6}$"
        )
        if (
            set(aggregate) != RESPONSIVENESS_AGGREGATE_FIELDS
            or aggregate.get("aggregate_kind") != "image-responsiveness-cohort"
            or aggregate.get("schema_version") != 1
            or aggregate.get("identity_errors") != []
            or not isinstance(aggregate.get("cohort_id"), str)
            or expected_cohort.fullmatch(aggregate["cohort_id"]) is None
        ):
            errors.append(
                f"responsiveness {role} aggregate envelope is invalid"
            )
        if aggregate.get("complete") is not True:
            errors.append(f"responsiveness {role} aggregate is incomplete")
        if aggregate.get("cohort_mode") != "formal":
            errors.append(f"responsiveness {role} aggregate is not a formal cohort")
        invalid_samples = aggregate.get("invalid_samples")
        if (
            not isinstance(invalid_samples, list)
            or aggregate.get("invalid_sample_count") != len(invalid_samples)
            or any(
                not isinstance(sample, dict)
                or set(sample) != {"sample", "reasons"}
                or not isinstance(sample.get("sample"), str)
                or not sample["sample"]
                or not isinstance(sample.get("reasons"), list)
                or not sample["reasons"]
                or any(
                    not isinstance(reason, str) or not reason
                    for reason in sample["reasons"]
                )
                for sample in invalid_samples
            )
        ):
            errors.append(
                f"responsiveness {role} invalid sample evidence is inconsistent"
            )
    if not valid_expected_count(baseline_expected):
        errors.append("responsiveness baseline expected sample count is invalid")
        return
    if not valid_expected_count(candidate_expected):
        errors.append("responsiveness candidate expected sample count is invalid")
        return
    if (
        baseline_expected != rules["baseline_count"]
        or baseline_aggregate.get("expected_variants")
        != rules["baseline_variants"]
        or baseline_aggregate.get("confirmation_order")
        != rules["baseline_order"]
        or baseline.get("variant") != rules["baseline_variant"]
    ):
        errors.append("responsiveness baseline cohort role does not match frozen contract")
    if (
        candidate_expected != rules["candidate_count"]
        or candidate_aggregate.get("expected_variants")
        != rules["candidate_variants"]
        or candidate_aggregate.get("confirmation_order")
        != rules["candidate_order"]
        or (
            compare_candidate
            and candidate.get("variant") != rules["candidate_variant"]
        )
    ):
        errors.append(
            "responsiveness confirmation cohort role does not match frozen contract"
        )
    verify_responsiveness_group_set(
        baseline_aggregate,
        rules["baseline_variants"],
        rules["baseline_count"],
        "baseline",
        errors,
    )
    verify_responsiveness_group_set(
        candidate_aggregate,
        rules["candidate_variants"],
        rules["candidate_count"],
        "confirmation",
        errors,
    )
    if compare_candidate:
        if candidate.get("samplesPerVariant") != candidate_expected:
            errors.append(
                "published samplesPerVariant does not match responsiveness aggregate"
            )
        if candidate.get("confirmationOrder") != candidate_aggregate.get(
            "confirmation_order"
        ):
            errors.append(
                "published confirmationOrder does not match responsiveness aggregate"
            )

    baseline_variant = baseline.get("variant")
    candidate_variant = candidate.get("variant")
    for cache_state, screening_suffix in (
        ("cold", "ColdValid"),
        ("same-session-warm", "WarmValid"),
    ):
        group = lookup_group(
            baseline_aggregate,
            baseline_variant,
            cache_state,
        )
        if group is None:
            errors.append(
                f"responsiveness baseline screening {cache_state} group is missing"
            )
            continue
        if group.get("valid_sample_count") != baseline_expected:
            errors.append(
                f"responsiveness baseline screening {cache_state} count is invalid"
            )
        screening = baseline.get("screening", {})
        for prefix in ("responsiveness", "network"):
            if screening.get(f"{prefix}{screening_suffix}") != baseline_expected:
                errors.append(
                    f"published baseline {prefix} {cache_state} count does not match"
                )

    roles = {
        "baseline": baseline_variant,
    }
    if compare_candidate:
        roles["candidate"] = candidate_variant
    warm_groups = {}
    for role, variant in roles.items():
        for cache_state, screening_suffix in (
            ("cold", "ColdValid"),
            ("same-session-warm", "WarmValid"),
        ):
            group = lookup_group(candidate_aggregate, variant, cache_state)
            if group is None:
                errors.append(
                    f"responsiveness confirmation {role} {cache_state} group is missing"
                )
                continue
            if group.get("valid_sample_count") != candidate_expected:
                errors.append(
                    f"responsiveness confirmation {role} {cache_state} count is invalid"
                )
            if role == "candidate" and compare_candidate:
                screening = candidate.get("screening", {})
                for prefix in ("responsiveness", "network"):
                    if (
                        screening.get(f"{prefix}{screening_suffix}")
                        != candidate_expected
                    ):
                        errors.append(
                            f"published candidate {prefix} {cache_state} "
                            "count does not match"
                        )
            if cache_state == "same-session-warm":
                warm_groups[role] = group

    if not compare_candidate:
        return None

    published_metrics = candidate.get("primaryMetrics")
    if (
        not isinstance(published_metrics, list)
        or [
            metric.get("name")
            for metric in published_metrics
            if isinstance(metric, dict)
        ] != rules["primary_metrics"]
        or len(published_metrics) != len(rules["primary_metrics"])
    ):
        errors.append("published primaryMetrics does not match the frozen set")
        return None
    by_name = {
        metric.get("name"): metric
        for metric in published_metrics
        if isinstance(metric, dict)
    }
    acceptance_results = []
    for name in rules["primary_metrics"]:
        published = by_name.get(name)
        if published is None:
            errors.append(f"published primary metric is missing: {name}")
            continue
        for role, prefix in (("baseline", "baseline"), ("candidate", "candidate")):
            group = warm_groups.get(role)
            summary = group.get("metrics", {}).get(name, {}) if group else {}
            for aggregate_key, public_suffix in (("p50", "P50"), ("max", "Max")):
                private_value = summary.get(aggregate_key)
                public_value = published.get(f"{prefix}{public_suffix}")
                if (
                    not finite_number(private_value)
                    or not finite_number(public_value)
                    or private_value != public_value
                ):
                    errors.append(
                        f"published {prefix} {name} {aggregate_key} does not match"
                    )
        baseline_summary = warm_groups.get("baseline", {}).get("metrics", {}).get(
            name,
            {},
        )
        candidate_summary = warm_groups.get("candidate", {}).get("metrics", {}).get(
            name,
            {},
        )
        acceptance_results.append(
            primary_metric_passes(name, baseline_summary, candidate_summary)
        )
        expected_noise_budget = (
            baseline_summary.get("p50") * 0.05
            if name == "scenario_images_terminal_ms"
            and finite_number(baseline_summary.get("p50"))
            else 0
        )
        if (
            not finite_number(published.get("noiseBudget"))
            or not approximately_equal(
                published.get("noiseBudget"),
                expected_noise_budget,
            )
        ):
            errors.append(f"published {name} noise budget does not match")
    return all(acceptance_results)


def verify_source_identity(
    aggregates,
    public,
    errors,
    expected_app_commit=None,
):
    identities = [
        aggregate.get("source_identity")
        for aggregate in aggregates
    ]
    if any(not isinstance(identity, dict) for identity in identities):
        errors.append("private aggregate source identity is missing")
        return
    if any(identity != identities[0] for identity in identities[1:]):
        errors.append("private aggregate source identities do not match")
        return
    public_source = public.get("source", {})
    if "deviceIdentifierDigest" in public_source:
        errors.append("private device identity digest leaked into published source")
    if set(identities[0]) != set(SOURCE_IDENTITY_FIELDS):
        errors.append("private aggregate source identity fields do not match")
        return
    digest = identities[0].get("deviceIdentifierDigest")
    if (
        not isinstance(digest, str)
        or re.fullmatch(r"sha256:[0-9a-f]{64}", digest) is None
    ):
        errors.append("private device identity digest is invalid")
    for field in PUBLIC_SOURCE_IDENTITY_FIELDS:
        private_value = identities[0].get(field)
        public_value = public_source.get(field)
        if (
            not isinstance(private_value, str)
            or not private_value.strip()
            or private_value != public_value
        ):
            errors.append(f"published source identity does not match: {field}")
    if (
        expected_app_commit is not None
        and identities[0].get("appCommit") != expected_app_commit
    ):
        errors.append("published app commit does not match expected commit")


def verify_memory(aggregate, public, contract, errors):
    public_candidate = public.get("candidate")
    candidate = public_candidate if isinstance(public_candidate, dict) else {}
    compare_candidate = isinstance(public_candidate, dict)
    baseline = public.get("baseline", {})
    expected = aggregate.get("samples_per_variant")
    rules = frozen_rules(contract, public.get("screen"))
    expected_cohort = re.compile(
        rf"^{re.escape(public.get('screen', ''))}-memory-formal-\d{{8}}-\d{{6}}$"
    )
    if (
        set(aggregate) != MEMORY_AGGREGATE_FIELDS
        or aggregate.get("aggregate_kind") != "image-memory-cohort"
        or aggregate.get("schema_version") != 1
        or aggregate.get("identity_errors") != []
        or aggregate.get("memory_series_length") != rules["memory_reentries"]
        or aggregate.get("samples_per_series") != rules["memory_reentries"] + 1
        or not isinstance(aggregate.get("cohort_id"), str)
        or expected_cohort.fullmatch(aggregate["cohort_id"]) is None
    ):
        errors.append("memory aggregate envelope is invalid")
    if aggregate.get("cohort_mode") != "formal":
        errors.append("memory aggregate is not a formal cohort")
    if not isinstance(expected, int) or isinstance(expected, bool) or expected <= 0:
        errors.append("memory expected sample count is invalid")
        return
    expected_label_variants = rules["memory_label_variants"]
    actual_label_variants = aggregate.get("label_variants")
    if (
        expected != rules["memory_count"]
        or not isinstance(actual_label_variants, dict)
        or not isinstance(expected_label_variants, dict)
        or list(actual_label_variants.items())
        != list(expected_label_variants.items())
    ):
        errors.append("memory cohort role does not match frozen contract")
    public_sections = [("baseline", baseline)]
    if compare_candidate:
        public_sections.append(("candidate", candidate))
    for role, section in public_sections:
        if section.get("screening", {}).get("memorySeriesValid") != expected:
            errors.append(f"published {role} memory sample count does not match")

    if aggregate.get("confirmation_order") != rules["memory_order"]:
        errors.append("memory aggregate does not use the frozen formal order")

    private_baseline = aggregate.get("baseline", {})
    private_candidate = aggregate.get("candidate", {})
    for role, summaries in (
        ("baseline", private_baseline),
        ("candidate", private_candidate),
    ):
        if not isinstance(summaries, dict) or set(summaries) != MEMORY_METRICS:
            errors.append(f"memory {role} metric set is invalid")
            continue
        for summary in summaries.values():
            values = summary.get("values") if isinstance(summary, dict) else None
            if (
                not isinstance(values, list)
                or len(values) != expected
                or any(not finite_number(value) for value in values)
            ):
                errors.append(f"memory {role} metric sample count is invalid")
                continue
            median = statistics.median(values)
            mad = statistics.median(abs(value - median) for value in values)
            if (
                not finite_number(summary.get("median"))
                or not finite_number(summary.get("mad"))
                or not approximately_equal(summary["median"], median)
                or not approximately_equal(summary["mad"], mad)
            ):
                errors.append(f"memory {role} metric summary is inconsistent")
    private_guardrails = aggregate.get("guardrails", {})
    baseline_peak = private_baseline.get("cumulative_peak_bytes", {}).get("median")
    candidate_peak = private_candidate.get("cumulative_peak_bytes", {}).get("median")
    baseline_idle = private_baseline.get("idle_growth_bytes", {})
    candidate_idle = private_candidate.get("idle_growth_bytes", {})
    candidate_slope = private_candidate.get(
        "idle_slope_bytes_per_reentry",
        {},
    )
    if (
        finite_number(baseline_peak)
        and finite_number(candidate_peak)
        and finite_number(baseline_idle.get("median"))
        and finite_number(baseline_idle.get("mad"))
        and finite_number(candidate_idle.get("median"))
        and finite_number(candidate_slope.get("median"))
    ):
        expected_peak_delta = candidate_peak - baseline_peak
        expected_peak_budget = max(10 * 1024 * 1024, baseline_peak * 0.15)
        expected_noise_budget = max(
            baseline_idle["median"] + 3 * baseline_idle["mad"],
            3 * 1024 * 1024,
        )
        expected_slope_budget = expected_noise_budget / 6
        if (
            not approximately_equal(
                private_guardrails.get("cumulative_peak_increase_bytes"),
                expected_peak_delta,
            )
            or not approximately_equal(
                private_guardrails.get("cumulative_peak_increase_budget_bytes"),
                expected_peak_budget,
            )
            or not approximately_equal(
                private_guardrails.get("idle_growth_noise_budget_bytes"),
                expected_noise_budget,
            )
            or not approximately_equal(
                private_guardrails.get("idle_slope_budget_bytes_per_reentry"),
                expected_slope_budget,
            )
        ):
            errors.append("memory aggregate guardrails are inconsistent")
        expected_checks = {
            "candidate_idle_growth_within_noise": (
                candidate_idle["median"] <= expected_noise_budget
            ),
            "candidate_idle_slope_within_noise": (
                candidate_slope["median"] <= expected_slope_budget
            ),
            "candidate_peak_increase_within_guardrail": (
                expected_peak_delta < expected_peak_budget
            ),
        }
        expected_status = (
            "adopt" if all(expected_checks.values()) else "reject-guardrail"
        )
        if (
            aggregate.get("checks") != expected_checks
            or aggregate.get("status") != expected_status
        ):
            errors.append("memory aggregate checks or status are inconsistent")
        if compare_candidate:
            published_guardrail_checks = candidate.get("guardrails", {})
            if (
                published_guardrail_checks.get("peakMemoryPassed")
                != expected_checks["candidate_peak_increase_within_guardrail"]
                or published_guardrail_checks.get("memoryAccumulationPassed")
                != (
                    expected_checks["candidate_idle_growth_within_noise"]
                    and expected_checks["candidate_idle_slope_within_noise"]
                )
            ):
                errors.append(
                    "published memory guardrail status does not match aggregate"
                )
    if not compare_candidate:
        return
    published_guardrails = candidate.get("guardrails", {})
    comparisons = (
        (
            private_baseline.get("cumulative_peak_bytes", {}).get("median"),
            published_guardrails.get("cumulativePeakMedianBytes", {}).get("baseline"),
            "baseline cumulative peak median",
        ),
        (
            private_candidate.get("cumulative_peak_bytes", {}).get("median"),
            published_guardrails.get("cumulativePeakMedianBytes", {}).get("candidate"),
            "candidate cumulative peak median",
        ),
        (
            private_guardrails.get("cumulative_peak_increase_bytes"),
            published_guardrails.get("cumulativePeakMedianBytes", {}).get("delta"),
            "cumulative peak delta",
        ),
        (
            private_guardrails.get("cumulative_peak_increase_budget_bytes"),
            published_guardrails.get("cumulativePeakMedianBytes", {}).get("budget"),
            "cumulative peak budget",
        ),
        (
            private_baseline.get("idle_growth_bytes", {}).get("median"),
            published_guardrails.get("idleAccumulation", {}).get(
                "baselineGrowthMedianBytes"
            ),
            "baseline idle growth median",
        ),
        (
            private_baseline.get("idle_growth_bytes", {}).get("mad"),
            published_guardrails.get("idleAccumulation", {}).get(
                "baselineGrowthMadBytes"
            ),
            "baseline idle growth MAD",
        ),
        (
            private_candidate.get("idle_growth_bytes", {}).get("median"),
            published_guardrails.get("idleAccumulation", {}).get(
                "candidateGrowthMedianBytes"
            ),
            "candidate idle growth median",
        ),
        (
            private_guardrails.get("idle_growth_noise_budget_bytes"),
            published_guardrails.get("idleAccumulation", {}).get("noiseBudgetBytes"),
            "idle growth noise budget",
        ),
        (
            private_baseline.get("idle_slope_bytes_per_reentry", {}).get("median"),
            published_guardrails.get("idleAccumulation", {}).get(
                "baselineSlopeMedianBytesPerReentry"
            ),
            "baseline idle slope median",
        ),
        (
            private_candidate.get("idle_slope_bytes_per_reentry", {}).get("median"),
            published_guardrails.get("idleAccumulation", {}).get(
                "candidateSlopeMedianBytesPerReentry"
            ),
            "candidate idle slope median",
        ),
        (
            private_guardrails.get("idle_slope_budget_bytes_per_reentry"),
            published_guardrails.get("idleAccumulation", {}).get(
                "slopeBudgetBytesPerReentry"
            ),
            "idle slope budget",
        ),
    )
    for private_value, public_value, label in comparisons:
        if (
            not finite_number(private_value)
            or not finite_number(public_value)
            or private_value != public_value
        ):
            errors.append(f"published {label} does not match memory aggregate")


def verify_publication(
    baseline_responsiveness,
    candidate_responsiveness,
    memory,
    public,
    contract,
    expected_app_commit=None,
):
    errors = []
    screen = public.get("screen")
    verdict = public.get("verdict")
    candidate = public.get("candidate")
    try:
        allowed_verdicts = contract["verdicts"]
    except (KeyError, TypeError):
        allowed_verdicts = []
    if verdict not in allowed_verdicts:
        errors.append("published verdict is not in the frozen contract")
    elif verdict == "reject-no-problem":
        if candidate is not None:
            errors.append("reject-no-problem publication must not include a candidate")
    elif verdict in {"adopt", "reject-no-improvement", "reject-guardrail"}:
        if not isinstance(candidate, dict):
            errors.append(f"{verdict} publication must include a candidate")
    elif verdict == "inconclusive" and candidate is not None and not isinstance(
        candidate,
        dict,
    ):
        errors.append("inconclusive candidate must be an object or null")
    if (
        screen not in {"trainer-home", "trainee-home"}
        or baseline_responsiveness.get("screen") != screen
        or candidate_responsiveness.get("screen") != screen
        or memory.get("screen") != screen
    ):
        errors.append("screen identity does not match across inputs")
    if public.get("sealed") is not True:
        errors.append("published result is not sealed")
    if public.get("evidenceClass") != "physical-device":
        errors.append("published evidence class is not physical-device")

    source = public.get("source", {})
    if source.get("buildConfiguration") != "Profile":
        errors.append("published build configuration is not Profile")
    if source.get("attestationScope") != "same-profile-executable-physical-comparison":
        errors.append("published source attestation scope is invalid")
    if not isinstance(source.get("attestationKind"), str) or not source["attestationKind"]:
        errors.append("published source attestation kind is missing")
    if isinstance(candidate, dict) and candidate.get("sameProfileExecutable") is not True:
        errors.append("published same-profile executable attestation is missing")
    if (
        source.get("finalCommitEquivalent") is not True
        and (
            not isinstance(source.get("sourceAttestationLimitation"), str)
            or not source["sourceAttestationLimitation"].strip()
        )
    ):
        errors.append("published source attestation limitation is missing")

    verify_source_identity(
        (baseline_responsiveness, candidate_responsiveness, memory),
        public,
        errors,
        expected_app_commit,
    )
    measured_acceptance = verify_responsiveness(
        baseline_responsiveness,
        candidate_responsiveness,
        public,
        contract,
        errors,
    )
    verify_memory(memory, public, contract, errors)
    if isinstance(candidate, dict):
        if (
            not isinstance(measured_acceptance, bool)
            or candidate.get("acceptancePassed") is not measured_acceptance
        ):
            errors.append(
                "published acceptancePassed does not match private aggregates"
            )
        if verdict == "adopt" and measured_acceptance is not True:
            errors.append("adopt verdict requires measured acceptance")
        if verdict == "reject-no-improvement" and measured_acceptance is not False:
            errors.append(
                "reject-no-improvement verdict contradicts measured acceptance"
            )
    return errors


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--baseline-responsiveness-aggregate",
        type=Path,
        required=True,
    )
    parser.add_argument(
        "--candidate-responsiveness-aggregate",
        type=Path,
        required=True,
    )
    parser.add_argument("--memory-aggregate", type=Path, required=True)
    parser.add_argument("--public-result", type=Path, required=True)
    parser.add_argument("--contract", type=Path, required=True)
    parser.add_argument("--expected-app-commit")
    args = parser.parse_args()
    if (
        args.expected_app_commit is not None
        and re.fullmatch(r"[0-9a-f]{40}", args.expected_app_commit) is None
    ):
        parser.error("--expected-app-commit must be a 40-character lowercase SHA")
    try:
        errors = verify_publication(
            read_json(args.baseline_responsiveness_aggregate),
            read_json(args.candidate_responsiveness_aggregate),
            read_json(args.memory_aggregate),
            read_json(args.public_result),
            read_json(args.contract),
            args.expected_app_commit,
        )
    except (OSError, ValueError, json.JSONDecodeError):
        print(json.dumps({
            "verified": False,
            "errors": ["an input could not be read or parsed"],
        }))
        return 1
    print(json.dumps({"verified": not errors, "errors": errors}))
    return 0 if not errors else 2


if __name__ == "__main__":
    raise SystemExit(main())
