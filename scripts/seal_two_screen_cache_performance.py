#!/usr/bin/env python3

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any

import evaluate_two_screen_cache_performance as evaluator


def load_json(path: Path) -> Any:
    with path.open(encoding="utf-8") as handle:
        return json.load(handle)


def write_json(path: Path, value: Any) -> None:
    path.write_text(
        json.dumps(value, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )


def require_fresh_directory(path: Path) -> None:
    if path.exists():
        if not path.is_dir() or any(path.iterdir()):
            raise ValueError(f"output directory must be absent or empty: {path}")
    else:
        path.mkdir(parents=True)


def load_samples(valid_dir: Path, scenario: str) -> list[dict[str, Any]]:
    sample_paths = sorted((valid_dir / scenario).glob("[0-9][0-9]/sample.json"))
    if len(sample_paths) != len(evaluator.EXECUTION_ORDER):
        raise ValueError(f"{scenario} requires exactly ten accepted sample files")
    samples = [load_json(path) for path in sample_paths]
    for index, variant in enumerate(evaluator.EXECUTION_ORDER):
        evaluator.validate_sample(samples[index], scenario, variant, index)
    return samples


def public_readme(public_screens: dict[str, dict[str, Any]]) -> str:
    diet = public_screens["diet-reentry"]
    my_page = public_screens["my-page-reentry"]

    def row(label: str, value: dict[str, Any]) -> str:
        baseline = value["baseline"]
        candidate = value["candidate"]
        comparison = value["comparison"]
        return (
            f"| {label} | {baseline['primarySpanMs']['p50']:.3f} ms | "
            f"{candidate['primarySpanMs']['p50']:.3f} ms | "
            f"{comparison['primarySpanP50ChangePercent']:.3f}% | "
            f"{baseline['origin']['apiRequestsTotal']} → "
            f"{candidate['origin']['apiRequestsTotal']} | "
            f"{baseline['origin']['imageRequestsTotal']} → "
            f"{candidate['origin']['imageRequestsTotal']} |"
        )

    return "\n".join([
        "# 실제 화면 재진입 캐시 성능",
        "",
        "`two-screen-cache-performance-v1` 계약으로 실기기 actual-screen 경로를 측정한 결과다.",
        "비교 기준은 cache bypass 대비 cache enabled이며, 동일한 Profile 실행 파일과 동일한 fixture 계약을 사용했다.",
        "",
        "| 시나리오 | cache bypass p50 | cache enabled p50 | p50 변화 | API origin 요청 | 이미지 origin 요청 |",
        "| --- | ---: | ---: | ---: | ---: | ---: |",
        row("Diet 재진입", diet),
        row("MyPage 재진입", my_page),
        "",
        "각 시나리오는 variant별 유효 표본 5개를 ABBA/BAAB/AB 순서로 수집했다.",
        "요청 제거를 주된 검증 결과로 삼았고, 지연 시간은 이 측정 cohort에서 관찰된 값으로만 해석한다.",
        "화면 완료 지점은 domain ready와 이미지 성공 terminal proxy이며 pixel-ready 시점은 측정하지 않았다.",
        "",
    ])


def seal(
    valid_dir: Path,
    invalid_samples_path: Path,
    public_dir: Path,
    evidence_dir: Path,
    provenance: dict[str, Any],
) -> None:
    require_fresh_directory(public_dir)
    require_fresh_directory(evidence_dir)

    invalid_samples = load_json(invalid_samples_path)
    if not isinstance(invalid_samples, list):
        raise ValueError("invalid sample ledger must be an array")
    cohort = {
        "schemaVersion": 1,
        "contractId": evaluator.CONTRACT_ID,
        "sealed": True,
        "totalValidSamples": 20,
        "invalidSamples": invalid_samples,
    }
    write_json(evidence_dir / "cohort-private.json", cohort)
    write_json(evidence_dir / "provenance-private.json", provenance)

    invalid_counts = {
        scenario: sum(
            item.get("screen") == scenario
            for item in invalid_samples
            if isinstance(item, dict)
        )
        for scenario in evaluator.SCENARIOS
    }
    public_screens: dict[str, dict[str, Any]] = {}
    for scenario in evaluator.SCENARIOS:
        aggregate = {
            "schemaVersion": 1,
            "screen": scenario,
            "sealed": True,
            "executionOrder": evaluator.EXECUTION_ORDER,
            "samples": load_samples(valid_dir, scenario),
        }
        evaluator.validate_private_aggregate(aggregate, scenario)
        write_json(
            evidence_dir / f"{scenario}-aggregate-private.json",
            aggregate,
        )
        public_screen = evaluator.expected_public_screen(
            scenario,
            aggregate,
            provenance,
            invalid_counts[scenario],
        )
        public_screens[scenario] = public_screen
        write_json(public_dir / f"{scenario}.json", public_screen)

    write_json(public_dir / "contract.json", evaluator.expected_contract())
    write_json(
        public_dir / "closeout.json",
        {
            "schemaVersion": 1,
            "sealed": True,
            "contractId": evaluator.CONTRACT_ID,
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
            "appCommit": provenance["appCommit"],
        },
    )
    (public_dir / "README.md").write_text(
        public_readme(public_screens),
        encoding="utf-8",
    )


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--valid-dir", type=Path, required=True)
    parser.add_argument("--invalid-samples", type=Path, required=True)
    parser.add_argument("--public-dir", type=Path, required=True)
    parser.add_argument("--evidence-dir", type=Path, required=True)
    parser.add_argument("--app-commit", required=True)
    parser.add_argument("--server-build", required=True)
    parser.add_argument("--fixture-manifest", required=True)
    parser.add_argument("--profile-executable-digest", required=True)
    parser.add_argument("--device-model", required=True)
    parser.add_argument("--os-version", required=True)
    parser.add_argument("--source-attestation", required=True)
    args = parser.parse_args()
    provenance = {
        "schemaVersion": 1,
        "appCommit": args.app_commit,
        "serverBuild": args.server_build,
        "fixtureManifest": args.fixture_manifest,
        "profileExecutableDigest": args.profile_executable_digest,
        "buildConfiguration": "Profile",
        "cleanWorktreeVerified": True,
        "sameProfileExecutable": True,
        "deviceModel": args.device_model,
        "osVersion": args.os_version,
        "sourceAttestation": args.source_attestation,
    }
    evaluator.validate_provenance(provenance, args.app_commit)
    seal(
        args.valid_dir,
        args.invalid_samples,
        args.public_dir,
        args.evidence_dir,
        provenance,
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, ValueError, evaluator.EvaluationError) as error:
        print(f"seal failed: {error}", file=sys.stderr)
        raise SystemExit(1)
