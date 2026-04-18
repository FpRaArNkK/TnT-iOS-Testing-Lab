#!/usr/bin/env python3

from __future__ import annotations

import argparse
from collections import Counter
import hashlib
import json
import math
import plistlib
import re
import shlex
import statistics
import struct
import sys
import zipfile
from pathlib import Path
from typing import Any


CONTRACT_ID = "two-screen-cache-performance-v2"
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
    re.compile(r"\bbearer\s+[a-z0-9._~+/=-]{8,}", re.IGNORECASE),
    re.compile(r"\b[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}\b", re.IGNORECASE),
    re.compile(
        r"\b(?:session(?:id)?|cookie|api[_-]?key|access[_-]?token|"
        r"refresh[_-]?token)\s*[:=]\s*[^\s,;]{6,}",
        re.IGNORECASE,
    ),
]
MACHO_MAGICS = {
    b"\xfe\xed\xfa\xce",
    b"\xce\xfa\xed\xfe",
    b"\xfe\xed\xfa\xcf",
    b"\xcf\xfa\xed\xfe",
    b"\xca\xfe\xba\xbe",
    b"\xbe\xba\xfe\xca",
    b"\xca\xfe\xba\xbf",
    b"\xbf\xba\xfe\xca",
}
THIN_MACHO_FORMATS = {
    b"\xce\xfa\xed\xfe": ("<", False),
    b"\xcf\xfa\xed\xfe": ("<", True),
    b"\xfe\xed\xfa\xce": (">", False),
    b"\xfe\xed\xfa\xcf": (">", True),
}
FAT_MACHO_FORMATS = {
    b"\xca\xfe\xba\xbe": (">", False),
    b"\xbe\xba\xfe\xca": ("<", False),
    b"\xca\xfe\xba\xbf": (">", True),
    b"\xbf\xba\xfe\xca": ("<", True),
}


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


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    try:
        with path.open("rb") as handle:
            for chunk in iter(lambda: handle.read(1024 * 1024), b""):
                digest.update(chunk)
    except OSError as error:
        fail(f"cannot hash evidence file {path}: {error}")
    return f"sha256:{digest.hexdigest()}"


def sha256_json(value: Any) -> str:
    payload = json.dumps(
        value,
        ensure_ascii=False,
        sort_keys=True,
        separators=(",", ":"),
    ).encode("utf-8")
    return f"sha256:{hashlib.sha256(payload).hexdigest()}"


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


def require_directory(path: Path, label: str) -> None:
    if not path.is_dir() or path.is_symlink():
        fail(f"{label} directory not found or unsafe: {path}")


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
            "releaseExecutableDigest",
            "regressionReceiptDigest",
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
    require_digest(
        provenance["releaseExecutableDigest"],
        "provenance-private.releaseExecutableDigest",
    )
    require_digest(
        provenance["regressionReceiptDigest"],
        "provenance-private.regressionReceiptDigest",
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
        if Counter(value["apiRoutes"]) != Counter(
            scenario_spec["bypassAPIRoutes"]
        ):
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
        {
            "schemaVersion",
            "screen",
            "sealed",
            "executionOrder",
            "samples",
            "sampleEvidence",
        },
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
    sample_evidence = aggregate["sampleEvidence"]
    if not isinstance(sample_evidence, list) or len(sample_evidence) != 10:
        fail(f"{scenario} must contain ten sample evidence records")
    run_ids: set[str] = set()
    for index, expected_variant in enumerate(EXECUTION_ORDER):
        validate_sample(samples[index], scenario, expected_variant, index)
        run_id = samples[index]["runId"]
        if run_id in run_ids:
            fail(f"{scenario} contains duplicate runId: {run_id}")
        run_ids.add(run_id)
        evidence = require_keys(
            sample_evidence[index],
            {
                "runId",
                "sequencePosition",
                "attempt",
                "traceDigest",
                "metadataDigest",
                "serverMetricsDigest",
                "sampleDigest",
                "extractorDigest",
            },
            f"{scenario}.sampleEvidence[{index}]",
        )
        if evidence["runId"] != run_id:
            fail(f"{scenario} sample evidence runId mismatch")
        if evidence["sequencePosition"] != index + 1:
            fail(f"{scenario} sample evidence sequence position mismatch")
        require_integer(
            evidence["attempt"],
            f"{scenario}.sampleEvidence[{index}].attempt",
            positive=True,
        )
        for digest_field in (
            "traceDigest",
            "metadataDigest",
            "serverMetricsDigest",
            "sampleDigest",
            "extractorDigest",
        ):
            require_digest(
                evidence[digest_field],
                f"{scenario}.sampleEvidence[{index}].{digest_field}",
            )
        if evidence["sampleDigest"] != sha256_json(samples[index]):
            fail(f"{scenario} sample evidence digest mismatch")
    return aggregate


def validate_raw_evidence(
    raw_dir: Path,
    aggregates: dict[str, dict[str, Any]],
    provenance: dict[str, Any],
) -> None:
    def validate_trace_archive(path: Path) -> None:
        try:
            with zipfile.ZipFile(path) as archive:
                entries = archive.infolist()
        except (OSError, zipfile.BadZipFile) as error:
            fail(f"raw trace archive is invalid: {error}")
        if not entries:
            fail("raw trace archive is empty")
        roots: set[str] = set()
        nonempty_file_count = 0
        for entry in entries:
            parts = Path(entry.filename).parts
            if (
                not parts
                or entry.filename.startswith("/")
                or ".." in parts
            ):
                fail("raw trace archive contains an unsafe path")
            roots.add(parts[0])
            mode = (entry.external_attr >> 16) & 0o170000
            if mode == 0o120000:
                fail("raw trace archive contains a symbolic link")
            if not entry.is_dir():
                if len(parts) < 2:
                    fail("raw trace archive root must be a directory package")
                if entry.file_size > 0:
                    nonempty_file_count += 1
        if len(roots) != 1 or not next(iter(roots)).endswith(".trace"):
            fail("raw trace archive must contain one .trace package")
        if nonempty_file_count == 0:
            fail("raw trace archive contains no nonempty files")

    require_directory(raw_dir, "raw evidence")
    extractor_digest = sha256_file(
        Path(__file__).with_name(
            "extract_two_screen_cache_performance_trace.py"
        )
    )

    for scenario, aggregate in aggregates.items():
        for index, sample in enumerate(aggregate["samples"]):
            accepted_dir = raw_dir / scenario / f"{index + 1:02d}"
            require_directory(
                accepted_dir,
                f"{scenario} raw evidence position {index + 1}",
            )
            paths = {
                "traceDigest": accepted_dir / "recording.trace.zip",
                "metadataDigest": accepted_dir / "metadata.json",
                "serverMetricsDigest": accepted_dir / "server-metrics.json",
            }
            for path in [
                *paths.values(),
                accepted_dir / "sample.json",
                accepted_dir / "provenance-private.json",
            ]:
                if not path.is_file() or path.is_symlink():
                    fail(f"raw evidence file is missing or unsafe: {path}")
            validate_trace_archive(paths["traceDigest"])

            raw_sample = load_json(accepted_dir / "sample.json")
            if raw_sample != sample:
                fail(f"{scenario} raw sample does not match private aggregate")
            raw_provenance = require_keys(
                load_json(accepted_dir / "provenance-private.json"),
                {
                    "schemaVersion",
                    "runId",
                    "sequencePosition",
                    "attempt",
                    "tracePathLocal",
                    "traceDigest",
                    "metadataDigest",
                    "serverMetricsDigest",
                    "sampleDigest",
                    "extractorDigest",
                },
                f"{scenario}.raw[{index}].provenance",
            )
            evidence = aggregate["sampleEvidence"][index]
            if (
                raw_provenance["schemaVersion"] != 1
                or raw_provenance["runId"] != sample["runId"]
                or raw_provenance["sequencePosition"] != index + 1
                or raw_provenance["attempt"] != evidence["attempt"]
            ):
                fail(f"{scenario} raw provenance identity mismatch")
            try:
                recorded_trace = Path(raw_provenance["tracePathLocal"]).resolve(
                    strict=True
                )
                expected_trace = paths["traceDigest"].resolve(strict=True)
            except (OSError, TypeError) as error:
                fail(f"{scenario} raw trace path is invalid: {error}")
            if recorded_trace != expected_trace:
                fail(
                    f"{scenario} raw trace path does not reference accepted evidence"
                )

            for field, path in paths.items():
                digest = sha256_file(path)
                if (
                    raw_provenance[field] != digest
                    or evidence[field] != digest
                ):
                    fail(f"{scenario} raw evidence digest mismatch: {field}")
            sample_digest = sha256_json(raw_sample)
            if (
                raw_provenance["sampleDigest"] != sample_digest
                or evidence["sampleDigest"] != sample_digest
            ):
                fail(f"{scenario} raw evidence digest mismatch: sampleDigest")
            if (
                raw_provenance["extractorDigest"] != extractor_digest
                or evidence["extractorDigest"] != extractor_digest
            ):
                fail(f"{scenario} raw evidence digest mismatch: extractorDigest")

            metadata = require_keys(
                load_json(paths["metadataDigest"]),
                {
                    "screen",
                    "variant",
                    "runId",
                    "serverBuild",
                    "fixtureVersion",
                    "fixtureManifest",
                },
                f"{scenario}.raw[{index}].metadata",
            )
            if metadata != {
                "screen": scenario,
                "variant": EXECUTION_ORDER[index],
                "runId": sample["runId"],
                "serverBuild": provenance["serverBuild"],
                "fixtureVersion": "two-surface-image-performance-v1",
                "fixtureManifest": provenance["fixtureManifest"],
            }:
                fail(f"{scenario} raw metadata identity mismatch")
            server_metrics = load_json(paths["serverMetricsDigest"])
            if (
                not isinstance(server_metrics, dict)
                or server_metrics.get("runId") != sample["runId"]
                or server_metrics.get("buildSha") != provenance["serverBuild"]
                or server_metrics.get("fixtureVersion")
                != "two-surface-image-performance-v1"
                or server_metrics.get("manifestId")
                != provenance["fixtureManifest"]
            ):
                fail(f"{scenario} raw server metrics identity mismatch")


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


def expected_closeout(expected_commit: str, *, passed: bool) -> dict[str, Any]:
    verdict = "PASSED" if passed else "PENDING"
    return {
        "schemaVersion": 1,
        "sealed": passed,
        "contractId": CONTRACT_ID,
        "verdict": verdict,
        "screenVerdicts": {
            "diet-reentry": verdict,
            "my-page-reentry": verdict,
        },
        "requestEliminationVerified": passed,
        "latencyClaimBoundary": "observed-cohort-only",
        "releaseCleanlinessPassed": passed,
        "regressionTestsPassed": passed,
        "privacyAuditPassed": passed,
        "publicationRequiresUserReview": True,
        "appCommit": expected_commit,
    }


def validate_closeout(value: Any, expected_commit: str) -> bool:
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
    passed = expected_closeout(expected_commit, passed=True)
    pending = expected_closeout(expected_commit, passed=False)
    if closeout == passed:
        return True
    if closeout == pending:
        return False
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


def validate_macho_executable(binary: bytes) -> None:
    def validate_thin(offset: int, size: int) -> None:
        slice_end = offset + size
        if size < 28 or slice_end > len(binary):
            fail("Release executable has an invalid Mach-O slice")
        format_info = THIN_MACHO_FORMATS.get(binary[offset:offset + 4])
        if format_info is None:
            fail("Release executable contains a non-Mach-O slice")
        endian, is_64_bit = format_info
        header_size = 32 if is_64_bit else 28
        if size < header_size:
            fail("Release executable has a truncated Mach-O header")
        file_type, command_count, command_bytes = struct.unpack_from(
            f"{endian}III",
            binary,
            offset + 12,
        )
        if file_type != 2:
            fail("Release Mach-O must use the executable file type")
        commands_start = offset + header_size
        commands_end = commands_start + command_bytes
        if (
            command_count == 0
            or command_bytes == 0
            or commands_end > slice_end
        ):
            fail("Release executable has invalid Mach-O load commands")

        cursor = commands_start
        has_ios_build_version = False
        has_code_signature = False
        for _ in range(command_count):
            if cursor + 8 > commands_end:
                fail("Release executable has a truncated Mach-O load command")
            command, command_size = struct.unpack_from(
                f"{endian}II",
                binary,
                cursor,
            )
            if command_size < 8 or cursor + command_size > commands_end:
                fail("Release executable has an invalid Mach-O load command")
            if command == 0x32:
                if command_size < 24:
                    fail("Release executable has an invalid build-version command")
                platform = struct.unpack_from(f"{endian}I", binary, cursor + 8)[0]
                has_ios_build_version = has_ios_build_version or platform == 2
            elif command == 0x1D:
                if command_size < 16:
                    fail("Release executable has an invalid code-signature command")
                data_offset, data_size = struct.unpack_from(
                    f"{endian}II",
                    binary,
                    cursor + 8,
                )
                if (
                    data_size == 0
                    or data_offset < header_size + command_bytes
                    or data_offset + data_size > size
                ):
                    fail("Release executable has an invalid code signature")
                has_code_signature = True
            cursor += command_size
        if cursor != commands_end:
            fail("Release executable load-command size mismatch")
        if not has_ios_build_version:
            fail("Release executable is not built for the iOS device platform")
        if not has_code_signature:
            fail("Release executable is missing its code signature")

    fat_info = FAT_MACHO_FORMATS.get(binary[:4])
    if fat_info is None:
        validate_thin(0, len(binary))
        return

    endian, is_64_bit = fat_info
    if len(binary) < 8:
        fail("Release executable has a truncated fat Mach-O header")
    architecture_count = struct.unpack_from(f"{endian}I", binary, 4)[0]
    entry_size = 32 if is_64_bit else 20
    table_end = 8 + architecture_count * entry_size
    if architecture_count == 0 or table_end > len(binary):
        fail("Release executable has an invalid fat Mach-O table")
    for index in range(architecture_count):
        entry_offset = 8 + index * entry_size
        if is_64_bit:
            slice_offset, slice_size = struct.unpack_from(
                f"{endian}QQ",
                binary,
                entry_offset + 8,
            )
        else:
            slice_offset, slice_size = struct.unpack_from(
                f"{endian}II",
                binary,
                entry_offset + 8,
            )
        validate_thin(slice_offset, slice_size)


def validate_release_binary(path: Path, expected_commit: str) -> str:
    if not path.is_file():
        fail(f"Release executable not found: {path}")
    try:
        binary = path.read_bytes()
    except OSError as error:
        fail(f"cannot read Release executable: {error}")
    if binary[:4] not in MACHO_MAGICS:
        fail("Release executable must be a Mach-O binary")
    validate_macho_executable(binary)
    info_plist = path.parent / "Info.plist"
    if not info_plist.is_file():
        fail("Release app Info.plist not found beside executable")
    try:
        with info_plist.open("rb") as handle:
            plist = plistlib.load(handle)
    except (OSError, plistlib.InvalidFileException) as error:
        fail(f"invalid Release app Info.plist: {error}")
    if plist.get("CFBundleExecutable") != path.name:
        fail("Release executable does not match Info.plist")
    if plist.get("TNTSourceCommit") != expected_commit:
        fail("Release app source commit does not match expected app commit")
    forbidden = [
        "TNT_SCREEN_CACHE_PERFORMANCE",
        "-TNTScreenCachePerformanceScreen",
        "-TNTAutomateScreenCachePerformance",
        "cache-bypass",
        "ScreenCacheAutomationController",
        "ScreenUseCasePerformanceAutomation",
        "TNTScreenCachePerformanceSelectTraineeMyPage",
        "TNTScreenCachePerformanceSelectTraineeHome",
        "ScreenCacheDietJourney",
        "ScreenCacheMyPageReentry",
        "RemoteImageCacheOutcome",
        "imagePerformanceSelectTraineeMyPage",
    ]
    leaked = [
        value
        for value in forbidden
        if value.encode("utf-8") in binary
    ]
    if leaked:
        fail(f"Profile-only measurement symbols leaked into Release: {leaked}")
    return sha256_file(path)


def validate_regression_receipt(path: Path, expected_commit: str) -> str:
    receipt = require_keys(
        load_json(path),
        {"schemaVersion", "appCommit", "passed", "commands"},
        "regression-receipt",
    )
    if receipt["schemaVersion"] != 1:
        fail("regression-receipt.schemaVersion must be 1")
    if receipt["appCommit"] != expected_commit:
        fail("regression receipt app commit mismatch")
    if require_bool(receipt["passed"], "regression-receipt.passed") is not True:
        fail("regression receipt must report passed")
    commands = receipt["commands"]
    if not isinstance(commands, list) or not commands:
        fail("regression receipt commands must be nonempty")
    required_names = {
        "presentation-profile-tests",
        "python-tooling-tests",
        "profile-build",
        "release-build",
    }

    def contains_flag(tokens: list[str], flag: str, value: str) -> bool:
        return any(
            tokens[index] == flag and tokens[index + 1] == value
            for index in range(len(tokens) - 1)
        )

    def validate_command_contract(name: str, command: str) -> None:
        try:
            tokens = shlex.split(command)
        except ValueError as error:
            fail(f"regression receipt command is not valid shell syntax: {error}")
        command_start = 0
        while (
            command_start < len(tokens)
            and re.fullmatch(
                r"[A-Za-z_][A-Za-z0-9_]*=.*",
                tokens[command_start],
            )
        ):
            command_start += 1
        executable_tokens = tokens[command_start:]
        basenames = [Path(token).name for token in executable_tokens]
        invokes_tuist = (
            bool(basenames)
            and (
                basenames[0] == "tuist"
                or basenames[:4] == ["mise", "exec", "--", "tuist"]
            )
        )
        invokes_python = bool(basenames) and basenames[0] in {"python", "python3"}
        if name == "presentation-profile-tests":
            valid = (
                invokes_tuist
                and "test" in tokens
                and "PresentationPerformanceTests" in tokens
                and contains_flag(tokens, "--configuration", "Profile")
                and contains_flag(
                    tokens,
                    "--test-targets",
                    "PresentationPerformanceTests/ScreenUseCasePerformanceMeasurementTests",
                )
            )
        elif name == "python-tooling-tests":
            valid = (
                invokes_python
                and "unittest" in tokens
                and {
                    "test_two_screen_cache_performance_trace.py",
                    "test_two_screen_cache_performance_evaluator.py",
                    "test_two_screen_cache_performance_sealer.py",
                }.issubset(basenames)
            )
        elif name in {"profile-build", "release-build"}:
            configuration = "Profile" if name == "profile-build" else "Release"
            valid = (
                invokes_tuist
                and "build" in tokens
                and contains_flag(tokens, "--configuration", configuration)
            )
        else:
            valid = False
        if not valid:
            fail(f"regression receipt command contract mismatch: {name}")

    observed_names: set[str] = set()
    for index, raw_command in enumerate(commands):
        command = require_keys(
            raw_command,
            {
                "name",
                "command",
                "exitCode",
                "outputPathLocal",
                "outputDigest",
            },
            f"regression-receipt.commands[{index}]",
        )
        name = command["name"]
        if not isinstance(name, str) or not name:
            fail("regression receipt command name must be nonempty")
        observed_names.add(name)
        if not isinstance(command["command"], str) or not command["command"].strip():
            fail("regression receipt command must be nonempty")
        validate_command_contract(name, command["command"])
        if command["exitCode"] != 0:
            fail(f"regression receipt command failed: {name}")
        output_digest = require_digest(
            command["outputDigest"],
            f"regression-receipt.commands[{index}].outputDigest",
        )
        output_path = Path(command["outputPathLocal"])
        if (
            not output_path.is_file()
            or output_path.is_symlink()
            or sha256_file(output_path) != output_digest
        ):
            fail(f"regression receipt output digest mismatch: {name}")
    if len(commands) != len(required_names) or observed_names != required_names:
        fail("regression receipt command set mismatch")
    return sha256_file(path)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--artifact-dir", required=True, type=Path)
    parser.add_argument("--publication-evidence-dir", required=True, type=Path)
    parser.add_argument("--raw-evidence-dir", required=True, type=Path)
    parser.add_argument("--release-binary", required=True, type=Path)
    parser.add_argument("--regression-receipt", required=True, type=Path)
    parser.add_argument("--expected-app-commit", required=True)
    parser.add_argument("--allow-pending-closeout", action="store_true")
    parser.add_argument("--finalize-closeout", action="store_true")
    args = parser.parse_args()
    if args.allow_pending_closeout and args.finalize_closeout:
        parser.error(
            "--allow-pending-closeout and --finalize-closeout are mutually exclusive"
        )
    return args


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

    private_aggregates: dict[str, dict[str, Any]] = {}
    for scenario in SCENARIOS:
        private_aggregate = validate_private_aggregate(
            load_json(
                args.publication_evidence_dir
                / f"{scenario}-aggregate-private.json"
            ),
            scenario,
        )
        private_aggregates[scenario] = private_aggregate
        expected_public = expected_public_screen(
            scenario,
            private_aggregate,
            provenance,
            invalid_counts[scenario],
        )
        if public_json[f"{scenario}.json"] != expected_public:
            fail(f"{scenario} public aggregate does not match sealed private evidence")
    validate_raw_evidence(
        args.raw_evidence_dir,
        private_aggregates,
        provenance,
    )

    closeout_passed = validate_closeout(
        public_json["closeout.json"],
        expected_commit,
    )
    release_digest = validate_release_binary(
        args.release_binary,
        expected_commit,
    )
    if release_digest != provenance["releaseExecutableDigest"]:
        fail("Release executable digest does not match private provenance")
    receipt_digest = validate_regression_receipt(
        args.regression_receipt,
        expected_commit,
    )
    if receipt_digest != provenance["regressionReceiptDigest"]:
        fail("regression receipt digest does not match private provenance")
    if not closeout_passed:
        if args.allow_pending_closeout:
            print(
                "PASS two-screen-cache-performance evidence verified; "
                "closeout remains PENDING for user review"
            )
            return 0
        if not args.finalize_closeout:
            fail("closeout is pending; rerun with --finalize-closeout after review")
        closeout_path = args.artifact_dir / "closeout.json"
        closeout_path.write_text(
            json.dumps(
                expected_closeout(expected_commit, passed=True),
                indent=2,
                sort_keys=True,
            ) + "\n",
            encoding="utf-8",
        )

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
