#!/usr/bin/env python3

from __future__ import annotations

import argparse
import hashlib
import json
import math
import re
import statistics
import subprocess
import sys
from pathlib import Path
from typing import Any


CONTRACT_ID = "two-screen-cache-performance-v1"
SCENARIOS = {
    "diet-reentry": {
        "primarySpan": "diet_journey_active",
        "requiredSpans": [
            "diet_home_reentry",
            "diet_detail_open",
            "diet_journey_active",
        ],
        "bypassAPIRoutes": [
            "/trainees/lessons/calendar",
            "/trainees/calendar/:date",
            "/trainees/diets/:dietId",
        ],
        "enabledFreshHitCount": 3,
    },
    "my-page-reentry": {
        "primarySpan": "my_page_reentry",
        "requiredSpans": ["my_page_reentry"],
        "bypassAPIRoutes": ["/members"],
        "enabledFreshHitCount": 1,
    },
}
EXECUTION_ORDER = [
    "cache-bypass",
    "cache-enabled",
    "cache-enabled",
    "cache-bypass",
    "cache-enabled",
    "cache-bypass",
    "cache-bypass",
    "cache-enabled",
    "cache-bypass",
    "cache-enabled",
]
PUBLIC_FILES = {
    "README.md",
    "contract.json",
    "diet-reentry.json",
    "my-page-reentry.json",
    "closeout.json",
}
PRIVATE_FILES = {
    "cohort-private.json",
    "diet-reentry-aggregate-private.json",
    "my-page-reentry-aggregate-private.json",
    "provenance-private.json",
}
FORBIDDEN_PUBLIC_KEYS = {
    "deviceid",
    "deviceidentifier",
    "deviceidentifierdigest",
    "localpath",
    "provenanceprivate",
    "rawhttpbody",
    "rawlog",
    "rawlogs",
    "requestlog",
    "requestlogs",
    "servermetrics",
    "servermetricspath",
    "serverurl",
    "tailscaleaddress",
    "trace",
    "tracepath",
    "udid",
}
FORBIDDEN_PUBLIC_VALUE_PATTERNS = [
    re.compile(r"(^|/)(Users|home)/", re.IGNORECASE),
    re.compile(r"(^|/)private/(tmp|var)(/|$)", re.IGNORECASE),
    re.compile(r"(^|/)(tmp|var/folders)/", re.IGNORECASE),
    re.compile(r"(https?|file)://", re.IGNORECASE),
    re.compile(r"\.trace(v3)?([^a-z0-9]|$)", re.IGNORECASE),
    re.compile(r"\b100\.\d{1,3}\.\d{1,3}\.\d{1,3}\b"),
    re.compile(r"^[0-9a-f]{8}-[0-9a-f]{16}$", re.IGNORECASE),
    re.compile(
        r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-"
        r"[0-9a-f]{4}-[0-9a-f]{12}$",
        re.IGNORECASE,
    ),
]


class EvaluationError(Exception):
    pass


def fail(message: str) -> None:
    raise EvaluationError(message)


def load_json(path: Path) -> Any:
    try:
        with path.open(encoding="utf-8") as handle:
            return json.load(
                handle,
                parse_constant=lambda value: fail(
                    f"non-finite JSON number in {path.name}: {value}"
                ),
            )
    except (OSError, json.JSONDecodeError) as error:
        fail(f"invalid JSON artifact {path}: {error}")


def normalized_key(value: str) -> str:
    return re.sub(r"[^a-z0-9]", "", value.lower())


def validate_public_privacy(value: Any, location: str) -> None:
    if isinstance(value, dict):
        for key, nested in value.items():
            if normalized_key(str(key)) in FORBIDDEN_PUBLIC_KEYS:
                fail(f"private key leaked into public artifact at {location}.{key}")
            validate_public_privacy(nested, f"{location}.{key}")
    elif isinstance(value, list):
        for index, nested in enumerate(value):
            validate_public_privacy(nested, f"{location}[{index}]")
    elif isinstance(value, str):
        if any(pattern.search(value) for pattern in FORBIDDEN_PUBLIC_VALUE_PATTERNS):
            fail(f"private value leaked into public artifact at {location}")


def require_keys(value: Any, expected: set[str], location: str) -> dict[str, Any]:
    if not isinstance(value, dict):
        fail(f"{location} must be an object")
    actual = set(value)
    if actual != expected:
        fail(
            f"{location} keys mismatch: "
            f"missing={sorted(expected - actual)}, unexpected={sorted(actual - expected)}"
        )
    return value


def require_sha40(value: Any, location: str) -> str:
    if not isinstance(value, str) or re.fullmatch(r"[0-9a-f]{40}", value) is None:
        fail(f"{location} must be a lowercase 40-character SHA")
    return value


def require_digest(value: Any, location: str) -> str:
    if not isinstance(value, str) or re.fullmatch(r"sha256:[0-9a-f]{64}", value) is None:
        fail(f"{location} must be a sha256 digest")
    return value


def require_number(value: Any, location: str, *, positive: bool = False) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        fail(f"{location} must be a number")
    number = float(value)
    if not math.isfinite(number) or number < 0 or (positive and number <= 0):
        fail(f"{location} must be a finite {'positive' if positive else 'nonnegative'} number")
    return number


def require_integer(value: Any, location: str, *, positive: bool = False) -> int:
    number = require_number(value, location, positive=positive)
    if not number.is_integer():
        fail(f"{location} must be an integer")
    return int(number)


def require_bool(value: Any, location: str) -> bool:
    if not isinstance(value, bool):
        fail(f"{location} must be a boolean")
    return value


def median(values: list[float]) -> float:
    return float(statistics.median(values))


def mad(values: list[float]) -> float:
    center = median(values)
    return float(statistics.median(abs(value - center) for value in values))


def rounded(value: float) -> float:
    return round(value, 3)


def expected_contract() -> dict[str, Any]:
    return {
        "schemaVersion": 1,
        "contractId": CONTRACT_ID,
        "frozen": True,
        "comparison": {
            "baselineVariant": "cache-bypass",
            "candidateVariant": "cache-enabled",
            "sameProfileExecutableRequired": True,
            "historicalCommitComparison": False,
        },
        "claimBoundary": {
            "actualScreenPathRequired": True,
            "viewPresentedMeaning": "domain-ready-and-image-success-terminal-proxy",
            "pixelReadyClaim": False,
            "requestEliminationPrimary": True,
            "latencyReportedWithoutMinimumImprovementThreshold": True,
        },
        "sampling": {
            "validSamplesPerVariantAndScenario": 5,
            "executionOrder": EXECUTION_ORDER,
            "totalValidSamples": 20,
            "invalidSamplesPreservedPrivately": True,
        },
        "scenarios": {
            name: {
                "primarySpan": spec["primarySpan"],
                "requiredSpans": spec["requiredSpans"],
                "bypassAPIRoutes": spec["bypassAPIRoutes"],
                "bypassImageOriginCount": 1,
                "enabledAPIRoutes": [],
                "enabledImageOriginCount": 0,
                "enabledFreshHitCount": spec["enabledFreshHitCount"],
                "enabledImageSource": "memory",
            }
            for name, spec in SCENARIOS.items()
        },
        "validity": {
            "allowedThermalStates": ["nominal", "fair"],
            "singleBeginMarkerRequired": True,
            "singleViewPresentedMarkerRequired": True,
            "domainReadyBeforeViewPresentedRequired": True,
            "imageSuccessBeforeViewPresentedRequired": True,
            "traceAndServerIdentityRequired": True,
        },
        "publication": {
            "aggregateOnly": True,
            "externalPrivateEvidenceRequired": True,
            "releaseBinaryInspectionRequired": True,
            "userReviewRequired": True,
        },
    }


def validate_directory_entries(path: Path, expected: set[str], label: str) -> None:
    if not path.is_dir():
        fail(f"{label} directory not found: {path}")
    actual = {entry.name for entry in path.iterdir()}
    if actual != expected:
        fail(
            f"{label} directory contents mismatch: "
            f"missing={sorted(expected - actual)}, unexpected={sorted(actual - expected)}"
        )
    for name in expected:
        entry = path / name
        if entry.is_symlink() or not entry.is_file():
            fail(f"{label} artifact must be a regular non-symlink file: {entry}")


def validate_contract(path: Path) -> dict[str, Any]:
    contract = load_json(path)
    if contract != expected_contract():
        fail("frozen experiment contract mismatch")
    return contract


def validate_provenance(
    value: Any,
    expected_app_commit: str,
) -> dict[str, Any]:
    provenance = require_keys(
        value,
        {
            "schemaVersion",
            "appCommit",
            "serverBuild",
            "fixtureManifest",
            "profileExecutableDigest",
            "buildConfiguration",
            "cleanWorktreeVerified",
            "sameProfileExecutable",
            "deviceModel",
            "osVersion",
            "sourceAttestation",
        },
        "provenance-private",
    )
    if provenance["schemaVersion"] != 1:
        fail("provenance-private.schemaVersion must be 1")
    app_commit = require_sha40(provenance["appCommit"], "provenance-private.appCommit")
    if app_commit != expected_app_commit:
        fail("private provenance app commit does not match expected app commit")
    require_sha40(provenance["serverBuild"], "provenance-private.serverBuild")
    require_digest(provenance["fixtureManifest"], "provenance-private.fixtureManifest")
    require_digest(
        provenance["profileExecutableDigest"],
        "provenance-private.profileExecutableDigest",
    )
    if provenance["buildConfiguration"] != "Profile":
        fail("measurement must use the Profile build configuration")
    if require_bool(
        provenance["cleanWorktreeVerified"],
        "provenance-private.cleanWorktreeVerified",
    ) is not True:
        fail("measurement source must be a verified clean worktree")
    if require_bool(
        provenance["sameProfileExecutable"],
        "provenance-private.sameProfileExecutable",
    ) is not True:
        fail("both variants must use the same Profile executable")
    for field in ("deviceModel", "osVersion", "sourceAttestation"):
        if not isinstance(provenance[field], str) or not provenance[field].strip():
            fail(f"provenance-private.{field} must be nonempty")
    return provenance


def validate_sample(
    sample: Any,
    scenario: str,
    expected_variant: str,
    index: int,
) -> None:
    location = f"{scenario}.samples[{index}]"
    value = require_keys(
        sample,
        {
            "runId",
            "variant",
            "valid",
            "invalidReason",
            "spansMs",
            "apiRoutes",
            "apiResponseBytes",
            "imageOriginCount",
            "imageResponseBytes",
            "repositoryOutcomes",
            "imageSource",
            "beginMarkerCount",
            "viewPresentedMarkerCount",
            "domainReadyBeforeViewPresented",
            "imageSuccessBeforeViewPresented",
            "traceIdentityMatched",
            "serverIdentityMatched",
            "thermalState",
        },
        location,
    )
    if not isinstance(value["runId"], str) or not value["runId"]:
        fail(f"{location}.runId must be nonempty")
    if value["variant"] != expected_variant:
        fail(f"{location}.variant does not match frozen execution order")
    if require_bool(value["valid"], f"{location}.valid") is not True:
        fail(f"{location} is not a valid sealed sample")
    if value["invalidReason"] is not None:
        fail(f"{location}.invalidReason must be null for valid samples")

    scenario_spec = SCENARIOS[scenario]
    spans = require_keys(
        value["spansMs"],
        set(scenario_spec["requiredSpans"]),
        f"{location}.spansMs",
    )
    for span_name, span_value in spans.items():
        require_number(span_value, f"{location}.spansMs.{span_name}", positive=True)

    if expected_variant == "cache-bypass":
        if value["apiRoutes"] != scenario_spec["bypassAPIRoutes"]:
            fail(f"{location}.apiRoutes does not match the bypass route contract")
        if require_integer(
            value["imageOriginCount"],
            f"{location}.imageOriginCount",
        ) != 1:
            fail(f"{location} must perform one image origin request")
        expected_outcomes = ["miss"] * scenario_spec["enabledFreshHitCount"]
        if value["repositoryOutcomes"] != expected_outcomes:
            fail(f"{location}.repositoryOutcomes must contain only bypass misses")
        if value["imageSource"] != "network":
            fail(f"{location}.imageSource must be network")
    else:
        if value["apiRoutes"] != []:
            fail(f"{location}.apiRoutes must be empty when cache is enabled")
        if require_integer(
            value["imageOriginCount"],
            f"{location}.imageOriginCount",
        ) != 0:
            fail(f"{location} must eliminate the repeated image origin request")
        expected_outcomes = ["fresh_hit"] * scenario_spec["enabledFreshHitCount"]
        if value["repositoryOutcomes"] != expected_outcomes:
            fail(f"{location}.repositoryOutcomes must contain fresh cache hits")
        if value["imageSource"] != "memory":
            fail(f"{location}.imageSource must be memory")

    require_number(value["apiResponseBytes"], f"{location}.apiResponseBytes")
    require_number(value["imageResponseBytes"], f"{location}.imageResponseBytes")
    if expected_variant == "cache-enabled":
        if value["apiResponseBytes"] != 0 or value["imageResponseBytes"] != 0:
            fail(f"{location} must not receive repeated origin response bytes")
    if require_integer(
        value["beginMarkerCount"],
        f"{location}.beginMarkerCount",
    ) != 1:
        fail(f"{location} must contain exactly one begin marker")
    if require_integer(
        value["viewPresentedMarkerCount"],
        f"{location}.viewPresentedMarkerCount",
    ) != 1:
        fail(f"{location} must contain exactly one viewPresented marker")
    for field in (
        "domainReadyBeforeViewPresented",
        "imageSuccessBeforeViewPresented",
        "traceIdentityMatched",
        "serverIdentityMatched",
    ):
        if require_bool(value[field], f"{location}.{field}") is not True:
            fail(f"{location}.{field} must be true")
    if value["thermalState"] not in {"nominal", "fair"}:
        fail(f"{location}.thermalState must be nominal or fair")


def summarize_samples(
    samples: list[dict[str, Any]],
    scenario: str,
    variant: str,
) -> dict[str, Any]:
    spec = SCENARIOS[scenario]
    selected = [sample for sample in samples if sample["variant"] == variant]
    primary_values = [
        float(sample["spansMs"][spec["primarySpan"]]) for sample in selected
    ]
    return {
        "variant": variant,
        "validSamples": len(selected),
        "primarySpan": spec["primarySpan"],
        "primarySpanMs": {
            "p50": rounded(median(primary_values)),
            "max": rounded(max(primary_values)),
            "mad": rounded(mad(primary_values)),
        },
        "origin": {
            "apiRequestsTotal": sum(len(sample["apiRoutes"]) for sample in selected),
            "apiResponseBytesTotal": sum(
                int(sample["apiResponseBytes"]) for sample in selected
            ),
            "imageRequestsTotal": sum(
                int(sample["imageOriginCount"]) for sample in selected
            ),
            "imageResponseBytesTotal": sum(
                int(sample["imageResponseBytes"]) for sample in selected
            ),
        },
    }


def expected_public_screen(
    scenario: str,
    private_aggregate: dict[str, Any],
    provenance: dict[str, Any],
    invalid_count: int,
) -> dict[str, Any]:
    samples = private_aggregate["samples"]
    baseline = summarize_samples(samples, scenario, "cache-bypass")
    candidate = summarize_samples(samples, scenario, "cache-enabled")
    baseline_p50 = baseline["primarySpanMs"]["p50"]
    candidate_p50 = candidate["primarySpanMs"]["p50"]
    delta = rounded(candidate_p50 - baseline_p50)
    percent = rounded((delta / baseline_p50) * 100)
    return {
        "schemaVersion": 1,
        "screen": scenario,
        "evidenceClass": "physical-device-actual-screen",
        "sealed": True,
        "source": {
            "appCommit": provenance["appCommit"],
            "serverBuild": provenance["serverBuild"],
            "fixtureManifest": provenance["fixtureManifest"],
            "profileExecutableDigest": provenance["profileExecutableDigest"],
            "buildConfiguration": "Profile",
            "deviceModel": provenance["deviceModel"],
            "osVersion": provenance["osVersion"],
            "sourceAttestation": provenance["sourceAttestation"],
            "cleanWorktreeVerified": True,
            "sameProfileExecutable": True,
        },
        "sampling": {
            "executionOrder": ["ABBA", "BAAB", "AB"],
            "validSamplesPerVariant": 5,
            "invalidSamplesPreservedPrivately": invalid_count,
        },
        "baseline": baseline,
        "candidate": candidate,
        "comparison": {
            "primarySpanP50DeltaMs": delta,
            "primarySpanP50ChangePercent": percent,
            "apiOriginRequestEliminationPercent": 100,
            "imageOriginRequestEliminationPercent": 100,
            "latencyInterpretation": "measured-without-minimum-improvement-threshold",
        },
        "validity": {
            "actualScreenPathPassed": True,
            "viewPresentedOrderPassed": True,
            "requestContractPassed": True,
            "traceIdentityPassed": True,
            "serverIdentityPassed": True,
            "thermalGatePassed": True,
        },
        "claim": {
            "requestEliminationVerified": True,
            "pixelReadyClaim": False,
            "latencyClaimLimitedToObservedCohort": True,
        },
    }


def validate_private_aggregate(value: Any, scenario: str) -> dict[str, Any]:
    aggregate = require_keys(
        value,
        {"schemaVersion", "screen", "sealed", "executionOrder", "samples"},
        f"{scenario}-aggregate-private",
    )
    if aggregate["schemaVersion"] != 1:
        fail(f"{scenario} private aggregate schemaVersion must be 1")
    if aggregate["screen"] != scenario or aggregate["sealed"] is not True:
        fail(f"{scenario} private aggregate identity is invalid")
    if aggregate["executionOrder"] != EXECUTION_ORDER:
        fail(f"{scenario} private aggregate execution order mismatch")
    samples = aggregate["samples"]
    if not isinstance(samples, list) or len(samples) != 10:
        fail(f"{scenario} must contain ten valid samples")
    run_ids: set[str] = set()
    for index, expected_variant in enumerate(EXECUTION_ORDER):
        validate_sample(samples[index], scenario, expected_variant, index)
        run_id = samples[index]["runId"]
        if run_id in run_ids:
            fail(f"{scenario} contains duplicate runId: {run_id}")
        run_ids.add(run_id)
    return aggregate


def validate_cohort(value: Any) -> dict[str, Any]:
    cohort = require_keys(
        value,
        {
            "schemaVersion",
            "contractId",
            "sealed",
            "totalValidSamples",
            "invalidSamples",
        },
        "cohort-private",
    )
    if (
        cohort["schemaVersion"] != 1
        or cohort["contractId"] != CONTRACT_ID
        or cohort["sealed"] is not True
        or cohort["totalValidSamples"] != 20
    ):
        fail("cohort-private identity or sample count mismatch")
    invalid_samples = cohort["invalidSamples"]
    if not isinstance(invalid_samples, list):
        fail("cohort-private.invalidSamples must be an array")
    for index, item in enumerate(invalid_samples):
        value = require_keys(
            item,
            {"screen", "variant", "runId", "reason"},
            f"cohort-private.invalidSamples[{index}]",
        )
        if value["screen"] not in SCENARIOS:
            fail("invalid sample screen is unknown")
        if value["variant"] not in {"cache-bypass", "cache-enabled"}:
            fail("invalid sample variant is unknown")
        if not all(isinstance(value[key], str) and value[key] for key in ("runId", "reason")):
            fail("invalid sample runId and reason must be nonempty")
    return cohort


def validate_closeout(value: Any, expected_commit: str) -> None:
    closeout = require_keys(
        value,
        {
            "schemaVersion",
            "sealed",
            "contractId",
            "verdict",
            "screenVerdicts",
            "requestEliminationVerified",
            "latencyClaimBoundary",
            "releaseCleanlinessPassed",
            "regressionTestsPassed",
            "privacyAuditPassed",
            "publicationRequiresUserReview",
            "appCommit",
        },
        "closeout",
    )
    if closeout != {
        "schemaVersion": 1,
        "sealed": True,
        "contractId": CONTRACT_ID,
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
        "appCommit": expected_commit,
    }:
        fail("closeout artifact does not satisfy the frozen completion contract")


def validate_readme(path: Path) -> None:
    try:
        content = path.read_text(encoding="utf-8")
    except OSError as error:
        fail(f"cannot read public README: {error}")
    if CONTRACT_ID not in content:
        fail("public README must name the frozen contract")
    if "cache bypass 대비 cache enabled" not in content:
        fail("public README must preserve the comparison boundary")
    if "pixel-ready" in content.lower() and "측정하지" not in content:
        fail("public README must not claim pixel-ready timing")
    validate_public_privacy(content, "README.md")


def validate_release_binary(path: Path) -> None:
    if not path.is_file():
        fail(f"Release executable not found: {path}")
    result = subprocess.run(
        ["strings", str(path)],
        check=True,
        capture_output=True,
        text=True,
    )
    forbidden = [
        "TNT_SCREEN_CACHE_PERFORMANCE",
        "cache-bypass",
        "ScreenUseCasePerformanceAutomation",
        "imagePerformanceSelectTraineeMyPage",
    ]
    leaked = [value for value in forbidden if value in result.stdout]
    if leaked:
        fail(f"Profile-only measurement symbols leaked into Release: {leaked}")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--artifact-dir", required=True, type=Path)
    parser.add_argument("--publication-evidence-dir", required=True, type=Path)
    parser.add_argument("--release-binary", required=True, type=Path)
    parser.add_argument("--expected-app-commit")
    return parser.parse_args()


def main() -> int:
    args = parse_args()

    validate_directory_entries(args.artifact_dir, PUBLIC_FILES, "public artifact")
    validate_directory_entries(
        args.publication_evidence_dir,
        PRIVATE_FILES,
        "private evidence",
    )
    validate_contract(args.artifact_dir / "contract.json")

    public_json = {
        name: load_json(args.artifact_dir / name)
        for name in PUBLIC_FILES
        if name.endswith(".json")
    }
    for name, value in public_json.items():
        validate_public_privacy(value, name)
    validate_readme(args.artifact_dir / "README.md")

    raw_provenance = load_json(
        args.publication_evidence_dir / "provenance-private.json"
    )
    expected_commit = args.expected_app_commit
    if expected_commit is None:
        if not isinstance(raw_provenance, dict):
            fail("provenance-private must be an object")
        expected_commit = raw_provenance.get("appCommit")
    require_sha40(expected_commit, "expected-app-commit")
    provenance = validate_provenance(
        raw_provenance,
        expected_commit,
    )
    cohort = validate_cohort(
        load_json(args.publication_evidence_dir / "cohort-private.json")
    )
    invalid_counts = {
        scenario: sum(
            1 for item in cohort["invalidSamples"] if item["screen"] == scenario
        )
        for scenario in SCENARIOS
    }

    for scenario in SCENARIOS:
        private_aggregate = validate_private_aggregate(
            load_json(
                args.publication_evidence_dir
                / f"{scenario}-aggregate-private.json"
            ),
            scenario,
        )
        expected_public = expected_public_screen(
            scenario,
            private_aggregate,
            provenance,
            invalid_counts[scenario],
        )
        if public_json[f"{scenario}.json"] != expected_public:
            fail(f"{scenario} public aggregate does not match sealed private evidence")

    validate_closeout(public_json["closeout.json"], expected_commit)
    validate_release_binary(args.release_binary)

    print(
        "PASS two-screen-cache-performance: "
        "20 valid actual-screen samples, request elimination, provenance, "
        "privacy, regression closeout, and Release cleanliness verified"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except EvaluationError as error:
        print(f"FAIL two-screen-cache-performance: {error}", file=sys.stderr)
        raise SystemExit(1)
