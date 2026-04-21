#!/usr/bin/env python3

from __future__ import annotations

import argparse
import hashlib
import json
import math
import re
import statistics
import sys
from pathlib import Path
from typing import Any

import evaluate_portfolio_performance_checkpoint as checkpoint_evaluator
import evaluate_two_screen_cache_performance as legacy_evaluator


CONTRACT_ID = "portfolio-performance-v1"
SCENARIO_FILES = {
    "trainer-home-domain": "trainer-home-domain.json",
    "trainer-home-profile-image": "trainer-home-image.json",
    "trainee-home-diet-image": "trainee-home-image.json",
    "diet-reentry": "diet-reentry.json",
    "my-page-reentry": "my-page-reentry.json",
}
IMAGE_SCENARIOS = {
    "trainer-home-domain": (
        "trainer-home-responsiveness",
        "trainer_domain_action_to_ready_ms",
    ),
    "trainer-home-profile-image": (
        "trainer-home-responsiveness",
        "action_to_image_success_terminal_ms",
    ),
    "trainee-home-diet-image": (
        "trainee-home-responsiveness",
        "action_to_image_success_terminal_ms",
    ),
}
SCREEN_SCENARIOS = {
    "diet-reentry": "actionToViewPresentedMs",
    "my-page-reentry": "actionToViewPresentedMs",
}
VARIANTS = ("cache-bypass", "cache-enabled")
PRIVATE_ONLY_KEYS = {
    "deviceanonymousid",
    "deviceidentifierdigest",
    "fixturemanifest",
    "runid",
    "tracepathlocal",
    "outputpathlocal",
    "apppathlocal",
}


class SealError(ValueError):
    pass


def load_json(path: Path) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        raise SealError(f"could not read JSON: {path}") from error


def write_json(path: Path, value: Any) -> None:
    path.write_text(
        json.dumps(value, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return f"sha256:{digest.hexdigest()}"


def canonical_sha256(value: Any) -> str:
    payload = json.dumps(
        value,
        separators=(",", ":"),
        sort_keys=True,
    ).encode()
    return f"sha256:{hashlib.sha256(payload).hexdigest()}"


def require_fresh_directory(path: Path) -> None:
    if path.exists():
        if not path.is_dir() or any(path.iterdir()):
            raise SealError(f"output directory must be absent or empty: {path}")
    else:
        path.mkdir(parents=True)


def assert_storage_boundaries(
    repository: Path,
    public_dir: Path,
    private_root: Path,
    orchestration_dir: Path,
) -> None:
    repository = repository.resolve()
    public_dir = public_dir.resolve()
    private_root = private_root.resolve()
    orchestration_dir = orchestration_dir.resolve()
    try:
        public_dir.relative_to(repository)
    except ValueError as error:
        raise SealError("public artifact directory must be inside the repository") from error
    try:
        private_root.relative_to(repository)
    except ValueError:
        pass
    else:
        raise SealError("private evidence root must be outside the repository")
    try:
        orchestration_dir.relative_to(private_root)
    except ValueError as error:
        raise SealError(
            "orchestration evidence must be inside the private evidence root"
        ) from error


def summarize(values: list[float]) -> dict[str, float | int]:
    if not values or any(
        isinstance(value, bool)
        or not isinstance(value, (int, float))
        or not math.isfinite(value)
        for value in values
    ):
        raise SealError("summary values must be finite numbers")
    p50 = statistics.median(values)
    return {
        "count": len(values),
        "min": min(values),
        "p50": p50,
        "max": max(values),
        "mad": statistics.median(abs(value - p50) for value in values),
    }


def validate_contract(contract: dict[str, Any]) -> None:
    publication = contract.get("publication", {})
    if (
        contract.get("contractId") != CONTRACT_ID
        or contract.get("contractVersion") != "1.2.0"
        or contract.get("frozen") is not True
        or publication.get("publicFiles")
        != [
            "README.md",
            "contract.json",
            "manifest.json",
            "trainer-home-domain.json",
            "trainer-home-image.json",
            "trainee-home-image.json",
            "diet-reentry.json",
            "my-page-reentry.json",
            "closeout.json",
        ]
    ):
        raise SealError("public artifact contract is not portfolio-performance-v1.2.0")


def validate_cohort(cohort: dict[str, Any]) -> dict[str, str]:
    fixed = cohort.get("fixedFields")
    if (
        cohort.get("contractId") != CONTRACT_ID
        or cohort.get("contractVersion") != "1.2.0"
        or not isinstance(cohort.get("cohortId"), str)
        or not isinstance(fixed, dict)
    ):
        raise SealError("final cohort manifest is invalid")
    required = {
        "deviceModel",
        "iosVersion",
        "appCommit",
        "profileExecutableSha256",
        "releaseExecutableSha256",
        "fixtureServerBuild",
        "fixtureDatasetSha256",
    }
    if any(not isinstance(fixed.get(field), str) for field in required):
        raise SealError("final cohort manifest has incomplete fixed fields")
    return fixed


def validate_source_identity(source: Any, fixed: dict[str, str]) -> None:
    expected = {
        "appCommit": fixed["appCommit"],
        "serverBuild": fixed["fixtureServerBuild"],
        "fixtureDatasetSha256": fixed["fixtureDatasetSha256"],
        "profileExecutableDigest": fixed["profileExecutableSha256"],
        "buildConfiguration": "Profile",
        "deviceModel": fixed["deviceModel"],
        "osVersion": fixed["iosVersion"],
    }
    if not isinstance(source, dict) or any(
        source.get(field) != value for field, value in expected.items()
    ):
        raise SealError("measurement source identity does not match final cohort")


def load_image_samples(
    orchestration_dir: Path,
    child: str,
    fixed: dict[str, str],
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    base = orchestration_dir / child
    aggregate = load_json(base / "aggregate.json")
    if (
        not isinstance(aggregate, dict)
        or aggregate.get("complete") is not True
        or aggregate.get("expected_per_group") not in {10, 15}
        or aggregate.get("expected_variants") != list(VARIANTS)
    ):
        raise SealError(f"{child} formal aggregate is incomplete")
    validate_source_identity(aggregate.get("source_identity"), fixed)
    expected = aggregate["expected_per_group"]
    samples = [
        load_json(path)
        for path in sorted((base / "valid").glob("[AB]-*/warm.json"))
    ]
    if len(samples) != expected * 2:
        raise SealError(f"{child} warm sample count does not match aggregate")
    return samples, aggregate


def load_screen_samples(
    orchestration_dir: Path,
    scenario: str,
    fixed: dict[str, str],
) -> list[dict[str, Any]]:
    paths = sorted(
        (
            orchestration_dir
            / "two-screen-responsiveness"
            / "valid"
            / scenario
        ).glob("[0-9][0-9]/sample.json")
    )
    if len(paths) not in {20, 30}:
        raise SealError(f"{scenario} sample count must be 20 or 30")
    samples = [load_json(path) for path in paths]
    for sample in samples:
        if not isinstance(sample, dict) or sample.get("valid") is not True:
            raise SealError(f"{scenario} contains an invalid accepted sample")
        validate_source_identity(sample.get("source"), fixed)
    return samples


def validate_checkpoint(
    orchestration_dir: Path,
    scenario: str,
    samples: list[dict[str, Any]],
    child: str,
) -> dict[str, Any]:
    per_variant = len(samples) // 2
    checkpoint = "target" if per_variant == 10 else "maximum"
    stored = load_json(
        orchestration_dir / child / "checkpoints" / f"{scenario}-{checkpoint}.json"
    )
    recomputed = checkpoint_evaluator.evaluate(scenario, samples, checkpoint)
    if stored != recomputed:
        raise SealError(f"{scenario} checkpoint does not match accepted samples")
    if (
        stored["complete"] is not True
        or stored["requestContractPasses"] is not True
        or stored["latencyClassification"] == "PENDING"
        or (
            checkpoint == "target"
            and stored["targetStopConditionsPass"] is not True
        )
    ):
        raise SealError(f"{scenario} final checkpoint is not publishable")
    return stored


def metric_summary_by_variant(
    samples: list[dict[str, Any]],
    metric: str,
) -> dict[str, dict[str, float | int]]:
    result = {}
    for variant in VARIANTS:
        members = [
            sample for sample in samples
            if sample.get("variant") == variant and sample.get("valid") is True
        ]
        result[variant] = summarize([sample[metric] for sample in members])
    if result[VARIANTS[0]]["count"] != result[VARIANTS[1]]["count"]:
        raise SealError("variant sample counts differ")
    return result


def request_summary(
    scenario: str,
    samples: list[dict[str, Any]],
) -> dict[str, Any]:
    result: dict[str, Any] = {"contractPasses": True}
    for variant in VARIANTS:
        members = [sample for sample in samples if sample["variant"] == variant]
        if scenario == "trainer-home-domain":
            api_counts = [
                sample["trainer_domain_api_origin_request_count"]
                for sample in members
            ]
            api_bytes = [
                sample["trainer_domain_api_response_bytes"]
                for sample in members
            ]
            result[variant] = {
                "apiRequestsPerSample": summarize(api_counts),
                "apiResponseBytesPerSample": summarize(api_bytes),
            }
        elif scenario in {
            "trainer-home-profile-image",
            "trainee-home-diet-image",
        }:
            result[variant] = {
                "imageRequestsPerSample": summarize([
                    sample["origin_request_count"] for sample in members
                ]),
                "imageResponseBytesPerSample": summarize([
                    sample["origin_response_bytes"] for sample in members
                ]),
            }
        else:
            result[variant] = {
                "apiRequestsPerSample": summarize([
                    len(sample["apiRoutes"]) for sample in members
                ]),
                "apiResponseBytesPerSample": summarize([
                    sample["apiResponseBytes"] for sample in members
                ]),
                "imageRequestsPerSample": summarize([
                    sample["imageOriginCount"] for sample in members
                ]),
                "imageResponseBytesPerSample": summarize([
                    sample["imageResponseBytes"] for sample in members
                ]),
            }
    return result


def public_memory(memory: dict[str, Any]) -> dict[str, Any]:
    if memory.get("status") != "adopt" or not all(
        memory.get("checks", {}).values()
    ):
        raise SealError("memory guardrails did not pass")
    compact = {
        variant: {
            metric: {
                "p50": value["median"],
                "mad": value["mad"],
            }
            for metric, value in memory[variant].items()
        }
        for variant in ("baseline", "candidate")
    }
    return {
        "seriesPerVariant": memory["samples_per_variant"],
        "reentriesPerSeries": memory["memory_series_length"],
        "verdict": "PASS",
        "checks": memory["checks"],
        "guardrails": memory["guardrails"],
        **compact,
    }


def build_public_scenario(
    contract: dict[str, Any],
    scenario: str,
    samples: list[dict[str, Any]],
    checkpoint: dict[str, Any],
    memory: dict[str, Any] | None,
) -> dict[str, Any]:
    metric = checkpoint["primaryMetric"]
    summaries = metric_summary_by_variant(samples, metric)
    baseline = summaries["cache-bypass"]["p50"]
    candidate = summaries["cache-enabled"]["p50"]
    effect = baseline - candidate
    change_percent = None if baseline == 0 else effect / baseline * 100
    spec = contract["scenarios"][scenario]
    result = {
        "schemaVersion": 1,
        "contractId": CONTRACT_ID,
        "scenarioId": spec["scenarioId"],
        "scenario": scenario,
        "screen": spec["screen"],
        "sealed": True,
        "comparison": {
            "baseline": "cache-bypass",
            "candidate": "cache-enabled",
            "sameProfileExecutable": True,
        },
        "sampling": {
            "validPerVariant": summaries["cache-bypass"]["count"],
            "totalValid": len(samples),
            "checkpoint": checkpoint["checkpoint"],
        },
        "primaryMetric": {
            "name": spec["primaryMetric"],
            "unit": "ms",
            "cacheBypass": summaries["cache-bypass"],
            "cacheEnabled": summaries["cache-enabled"],
            "effectMs": effect,
            "improvementPercent": change_percent,
            "noiseFloorMs": checkpoint["noiseFloorMs"],
            "latencyClassification": checkpoint["latencyClassification"],
        },
        "origin": request_summary(scenario, samples),
        "claimBoundary": {
            "actualScreenPath": True,
            "requestEliminationIsPrimary": True,
            "latencyIsTerminalStateProxy": True,
            "pixelReady": False,
            "perceivedResponseTime": False,
        },
    }
    if memory is not None:
        result["memory"] = public_memory(memory)
    return result


def private_sha_manifest(private_root: Path) -> dict[str, Any]:
    entries = []
    manifest_path = private_root / "sha256-manifest.json"
    for path in sorted(private_root.rglob("*")):
        if path == manifest_path or path.is_dir():
            continue
        if path.is_symlink():
            raise SealError(f"private evidence may not contain symlinks: {path}")
        entries.append({
            "relativePath": str(path.relative_to(private_root)),
            "sizeBytes": path.stat().st_size,
            "sha256": sha256_file(path),
        })
    if not entries:
        raise SealError("private evidence root contains no evidence")
    manifest = {
        "schemaVersion": 1,
        "contractId": CONTRACT_ID,
        "fileCount": len(entries),
        "files": entries,
        "treeSha256": canonical_sha256(entries),
    }
    if manifest_path.exists():
        raise SealError("private SHA-256 manifest already exists")
    write_json(manifest_path, manifest)
    return manifest


def walk_keys(value: Any) -> set[str]:
    keys: set[str] = set()
    if isinstance(value, dict):
        for key, child in value.items():
            keys.add(str(key).lower())
            keys.update(walk_keys(child))
    elif isinstance(value, list):
        for child in value:
            keys.update(walk_keys(child))
    return keys


def validate_public_privacy(
    public_dir: Path,
    contract: dict[str, Any],
    private_root: Path,
) -> None:
    forbidden = {
        value.lower()
        for value in contract["publication"]["forbiddenPublicFields"]
    } | PRIVATE_ONLY_KEYS
    for path in public_dir.iterdir():
        text = path.read_text(encoding="utf-8")
        if str(private_root) in text or "/Users/" in text:
            raise SealError(f"public artifact contains a local path: {path.name}")
        if path.suffix == ".json":
            keys = walk_keys(json.loads(text))
            leaked = sorted(keys & forbidden)
            if leaked:
                raise SealError(
                    f"public artifact contains private fields: {path.name}: {leaked}"
                )
        if re.search(r"\b(?:\d{1,3}\.){3}\d{1,3}\b", text):
            raise SealError(f"public artifact contains an IP-like value: {path.name}")


def artifact_readme(scenarios: dict[str, dict[str, Any]]) -> str:
    labels = {
        "trainer-home-domain": "Trainer Home 도메인",
        "trainer-home-profile-image": "Trainer Home 이미지",
        "trainee-home-diet-image": "Trainee Home 이미지",
        "diet-reentry": "Diet 재진입",
        "my-page-reentry": "MyPage 재진입",
    }
    rows = []
    for scenario, value in scenarios.items():
        primary = value["primaryMetric"]
        rows.append(
            f"| {labels[scenario]} | {value['sampling']['validPerVariant']}회 | "
            f"{primary['cacheBypass']['p50']:.1f} ms | "
            f"{primary['cacheEnabled']['p50']:.1f} ms | "
            f"{primary['latencyClassification']} | PASS |"
        )
    return "\n".join([
        "# Portfolio Performance Evidence",
        "",
        "`portfolio-performance-v1` 계약으로 동일한 Profile 실행 파일에서",
        "`cache-bypass`와 `cache-enabled`를 실기기 actual-screen 경로로 비교한 공개 집계다.",
        "요청 제거를 주된 결과로 판정하며, 시간 값은 terminal-state proxy다.",
        "",
        "| 시나리오 | variant별 유효 표본 | bypass p50 | enabled p50 | 지연 판정 | 요청 계약 |",
        "| --- | ---: | ---: | ---: | --- | --- |",
        *rows,
        "",
        "원본 trace와 서버 로그는 공개하지 않고, private SHA-256 manifest의 digest만 `manifest.json`에 연결했다.",
        "pixel-ready·주관적 체감·운영 트래픽 감소는 이 자료의 주장 범위가 아니다.",
        "",
    ])


def seal(
    repository: Path,
    contract_path: Path,
    cohort_path: Path,
    orchestration_dir: Path,
    public_dir: Path,
    private_root: Path,
    release_digest: str,
    regression_receipt_digest: str,
) -> None:
    assert_storage_boundaries(
        repository,
        public_dir,
        private_root,
        orchestration_dir,
    )
    require_fresh_directory(public_dir)
    try:
        cohort_path.resolve().relative_to(private_root.resolve())
    except ValueError as error:
        raise SealError(
            "final cohort manifest must be inside the private evidence root"
        ) from error
    contract = load_json(contract_path)
    if not isinstance(contract, dict):
        raise SealError("contract root must be an object")
    validate_contract(contract)
    cohort = load_json(cohort_path)
    if not isinstance(cohort, dict):
        raise SealError("cohort manifest root must be an object")
    fixed = validate_cohort(cohort)
    if release_digest != fixed["releaseExecutableSha256"]:
        raise SealError("inspected Release digest does not match final cohort")

    orchestration = load_json(orchestration_dir / "orchestration-private.json")
    if (
        not isinstance(orchestration, dict)
        or orchestration.get("contractId") != CONTRACT_ID
        or orchestration.get("phase") != "all"
        or orchestration.get("mode") != "formal"
        or orchestration.get("completed") is not True
        or orchestration.get("repositoryCommit") != fixed["appCommit"]
        or orchestration.get("cohortId") != cohort["cohortId"]
        or orchestration.get("cohortManifestSha256") != sha256_file(cohort_path)
    ):
        raise SealError("formal orchestration receipt does not match final cohort")

    trainer_samples, _ = load_image_samples(
        orchestration_dir,
        "trainer-home-responsiveness",
        fixed,
    )
    trainee_samples, _ = load_image_samples(
        orchestration_dir,
        "trainee-home-responsiveness",
        fixed,
    )
    memory_by_screen = {}
    for screen in ("trainer-home", "trainee-home"):
        memory = load_json(orchestration_dir / f"{screen}-memory" / "aggregate.json")
        if not isinstance(memory, dict):
            raise SealError(f"{screen} memory aggregate is invalid")
        validate_source_identity(memory.get("source_identity"), fixed)
        memory_by_screen[screen] = memory

    samples_by_scenario = {
        "trainer-home-domain": trainer_samples,
        "trainer-home-profile-image": trainer_samples,
        "trainee-home-diet-image": trainee_samples,
        **{
            scenario: load_screen_samples(orchestration_dir, scenario, fixed)
            for scenario in SCREEN_SCENARIOS
        },
    }
    child_by_scenario = {
        scenario: child for scenario, (child, _) in IMAGE_SCENARIOS.items()
    } | {
        scenario: "two-screen-responsiveness"
        for scenario in SCREEN_SCENARIOS
    }
    checkpoints = {
        scenario: validate_checkpoint(
            orchestration_dir,
            scenario,
            samples,
            child_by_scenario[scenario],
        )
        for scenario, samples in samples_by_scenario.items()
    }

    scenarios = {}
    for scenario, samples in samples_by_scenario.items():
        memory = (
            memory_by_screen["trainer-home"]
            if scenario == "trainer-home-profile-image"
            else memory_by_screen["trainee-home"]
            if scenario == "trainee-home-diet-image"
            else None
        )
        value = build_public_scenario(
            contract,
            scenario,
            samples,
            checkpoints[scenario],
            memory,
        )
        scenarios[scenario] = value
        write_json(public_dir / SCENARIO_FILES[scenario], value)

    (public_dir / "contract.json").write_text(
        contract_path.read_text(encoding="utf-8"),
        encoding="utf-8",
    )
    (public_dir / "README.md").write_text(
        artifact_readme(scenarios),
        encoding="utf-8",
    )
    closeout = {
        "schemaVersion": 1,
        "contractId": CONTRACT_ID,
        "sealed": True,
        "evidenceVerdict": "PASSED",
        "scenarioLatencyVerdicts": {
            scenario: value["primaryMetric"]["latencyClassification"]
            for scenario, value in scenarios.items()
        },
        "requestContractsPassed": True,
        "memoryGuardrailsPassed": True,
        "releaseInspectionPassed": True,
        "regressionVerificationPassed": True,
        "appCommit": fixed["appCommit"],
        "releaseExecutableSha256": release_digest,
        "regressionReceiptSha256": regression_receipt_digest,
    }
    write_json(public_dir / "closeout.json", closeout)

    private_manifest = private_sha_manifest(private_root)
    public_manifest = {
        "schemaVersion": 1,
        "contractId": CONTRACT_ID,
        "contractVersion": contract["contractVersion"],
        "cohortId": cohort["cohortId"],
        "environment": {
            "deviceModel": fixed["deviceModel"],
            "iosVersion": fixed["iosVersion"],
            "configuration": "Profile",
        },
        "source": {
            "appCommit": fixed["appCommit"],
            "profileExecutableSha256": fixed["profileExecutableSha256"],
            "releaseExecutableSha256": fixed["releaseExecutableSha256"],
            "fixtureServerBuild": fixed["fixtureServerBuild"],
            "fixtureDatasetSha256": fixed["fixtureDatasetSha256"],
        },
        "privateEvidence": {
            "sha256ManifestDigest": sha256_file(
                private_root / "sha256-manifest.json"
            ),
            "treeSha256": private_manifest["treeSha256"],
            "rawEvidencePublished": False,
        },
        "publicArtifactDigests": {
            path.name: sha256_file(path)
            for path in sorted(public_dir.iterdir())
            if path.name != "manifest.json"
        },
    }
    write_json(public_dir / "manifest.json", public_manifest)
    validate_public_privacy(public_dir, contract, private_root)
    if {path.name for path in public_dir.iterdir()} != set(
        contract["publication"]["publicFiles"]
    ):
        raise SealError("public artifact file set does not match the frozen contract")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repository", type=Path, required=True)
    parser.add_argument("--contract", type=Path, required=True)
    parser.add_argument("--cohort-manifest", type=Path, required=True)
    parser.add_argument("--orchestration-dir", type=Path, required=True)
    parser.add_argument("--public-dir", type=Path, required=True)
    parser.add_argument("--private-root", type=Path, required=True)
    parser.add_argument("--release-binary", type=Path, required=True)
    parser.add_argument("--regression-receipt", type=Path, required=True)
    args = parser.parse_args()
    try:
        cohort = load_json(args.cohort_manifest)
        fixed = validate_cohort(cohort)
        release_digest = legacy_evaluator.validate_release_binary(
            args.release_binary,
            fixed["appCommit"],
        )
        regression_digest = legacy_evaluator.validate_regression_receipt(
            args.regression_receipt,
            fixed["appCommit"],
        )
        seal(
            args.repository.resolve(),
            args.contract.resolve(),
            args.cohort_manifest.resolve(),
            args.orchestration_dir.resolve(),
            args.public_dir.resolve(),
            args.private_root.resolve(),
            release_digest,
            regression_digest,
        )
    except (
        OSError,
        SealError,
        legacy_evaluator.EvaluationError,
    ) as error:
        print(f"Portfolio evidence sealing failed: {error}", file=sys.stderr)
        return 1
    print(args.public_dir.resolve())
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
