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


def load_samples(
    valid_dir: Path,
    scenario: str,
    provenance: dict[str, Any],
) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    sample_paths = sorted((valid_dir / scenario).glob("[0-9][0-9]/sample.json"))
    if len(sample_paths) != len(evaluator.EXECUTION_ORDER):
        raise ValueError(f"{scenario} requires exactly ten accepted sample files")
    samples = [load_json(path) for path in sample_paths]
    evidence: list[dict[str, Any]] = []
    for index, variant in enumerate(evaluator.EXECUTION_ORDER):
        evaluator.validate_sample(samples[index], scenario, variant, index)
        sample_path = sample_paths[index]
        accepted_dir = sample_path.parent
        raw_provenance = evaluator.require_keys(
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
            f"{scenario}.accepted[{index}].provenance",
        )
        if raw_provenance["schemaVersion"] != 1:
            raise ValueError("accepted sample provenance schemaVersion must be 1")
        if (
            raw_provenance["runId"] != samples[index]["runId"]
            or raw_provenance["sequencePosition"] != index + 1
        ):
            raise ValueError("accepted sample provenance identity mismatch")
        evaluator.require_integer(
            raw_provenance["attempt"],
            f"{scenario}.accepted[{index}].attempt",
            positive=True,
        )
        trace_path = Path(raw_provenance["tracePathLocal"])
        digest_sources = {
            "traceDigest": trace_path,
            "metadataDigest": accepted_dir / "metadata.json",
            "serverMetricsDigest": accepted_dir / "server-metrics.json",
            "extractorDigest": Path(__file__).with_name(
                "extract_two_screen_cache_performance_trace.py"
            ),
        }
        for field, source in digest_sources.items():
            expected = evaluator.require_digest(
                raw_provenance[field],
                f"{scenario}.accepted[{index}].{field}",
            )
            if evaluator.sha256_file(source) != expected:
                raise ValueError(
                    f"{scenario} accepted sample evidence digest mismatch: {field}"
                )
        expected_sample_digest = evaluator.require_digest(
            raw_provenance["sampleDigest"],
            f"{scenario}.accepted[{index}].sampleDigest",
        )
        if evaluator.sha256_json(samples[index]) != expected_sample_digest:
            raise ValueError(
                f"{scenario} accepted sample evidence digest mismatch: sampleDigest"
            )
        metadata = evaluator.require_keys(
            load_json(accepted_dir / "metadata.json"),
            {
                "screen",
                "variant",
                "runId",
                "serverBuild",
                "fixtureVersion",
                "fixtureManifest",
            },
            f"{scenario}.accepted[{index}].metadata",
        )
        if metadata != {
            "screen": scenario,
            "variant": variant,
            "runId": samples[index]["runId"],
            "serverBuild": provenance["serverBuild"],
            "fixtureVersion": "two-surface-image-performance-v1",
            "fixtureManifest": provenance["fixtureManifest"],
        }:
            raise ValueError(f"{scenario} accepted sample metadata mismatch")
        server_metrics = load_json(accepted_dir / "server-metrics.json")
        if (
            not isinstance(server_metrics, dict)
            or server_metrics.get("runId") != samples[index]["runId"]
            or server_metrics.get("buildSha") != provenance["serverBuild"]
            or server_metrics.get("fixtureVersion")
            != "two-surface-image-performance-v1"
            or server_metrics.get("manifestId") != provenance["fixtureManifest"]
        ):
            raise ValueError(f"{scenario} accepted server metrics identity mismatch")
        evidence.append({
            "runId": samples[index]["runId"],
            "sequencePosition": index + 1,
            "attempt": raw_provenance["attempt"],
            "traceDigest": raw_provenance["traceDigest"],
            "metadataDigest": raw_provenance["metadataDigest"],
            "serverMetricsDigest": raw_provenance["serverMetricsDigest"],
            "sampleDigest": expected_sample_digest,
            "extractorDigest": raw_provenance["extractorDigest"],
        })
    return samples, evidence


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
        f"`{evaluator.CONTRACT_ID}` 계약으로 실기기 actual-screen 경로를 측정한 결과다.",
        "비교 기준은 cache bypass 대비 cache enabled이며, 동일한 Profile 실행 파일과 동일한 fixture 계약을 사용했다.",
        "evaluator 증거 검증은 통과했으며, 공개 closeout은 사용자 검토 전까지 PENDING으로 유지한다.",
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
        samples, sample_evidence = load_samples(valid_dir, scenario, provenance)
        aggregate = {
            "schemaVersion": 1,
            "screen": scenario,
            "sealed": True,
            "executionOrder": evaluator.EXECUTION_ORDER,
            "samples": samples,
            "sampleEvidence": sample_evidence,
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
        evaluator.expected_closeout(provenance["appCommit"], passed=False),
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
    parser.add_argument("--release-binary", type=Path, required=True)
    parser.add_argument("--regression-receipt", type=Path, required=True)
    parser.add_argument("--device-model", required=True)
    parser.add_argument("--os-version", required=True)
    parser.add_argument("--source-attestation", required=True)
    args = parser.parse_args()
    release_digest = evaluator.validate_release_binary(
        args.release_binary,
        args.app_commit,
    )
    regression_receipt_digest = evaluator.validate_regression_receipt(
        args.regression_receipt,
        args.app_commit,
    )
    provenance = {
        "schemaVersion": 1,
        "appCommit": args.app_commit,
        "serverBuild": args.server_build,
        "fixtureManifest": args.fixture_manifest,
        "profileExecutableDigest": args.profile_executable_digest,
        "releaseExecutableDigest": release_digest,
        "regressionReceiptDigest": regression_receipt_digest,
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
