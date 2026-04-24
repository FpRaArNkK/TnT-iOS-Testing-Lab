#!/usr/bin/env python3

import importlib.util
import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


SCRIPT = Path(__file__).with_name("extract_trainer_home_memory_trace.py")
SPEC = importlib.util.spec_from_file_location("memory_trace", SCRIPT)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)
AGGREGATOR_SCRIPT = Path(__file__).with_name("aggregate_trainer_home_memory_series.py")
AGGREGATOR_SPEC = importlib.util.spec_from_file_location("memory_aggregate", AGGREGATOR_SCRIPT)
AGGREGATOR = importlib.util.module_from_spec(AGGREGATOR_SPEC)
AGGREGATOR_SPEC.loader.exec_module(AGGREGATOR)
MEMORY_COHORT = "trainee-home-memory-formal-20260415-120000"
COMPARISON_POSITIONS = {
    "C": (1, 4, 6, 7, 9),
    "D": (2, 3, 5, 8, 10),
}


def row(name, metadata="", event_type="Event", timestamp=1):
    return (
        f'<row><event-time>{timestamp}</event-time><event-type fmt="{event_type}" />'
        f'<signpost-name fmt="{name}" /><os-log-metadata fmt="{metadata}" /></row>'
    )


def valid_xml(
    screen="trainer-home",
    variant="existing-candidate",
    run_id="run-1",
    image_count=6,
):
    rows = []
    timestamp = 1
    identity = f"screen= {screen} variant= {variant} run_id= {run_id}"
    interval_name = "TrainerImageScenario" if screen == "trainer-home" else "TraineeImageScenario"
    for index in range(7):
        rows.append(row(interval_name, event_type="Begin", timestamp=timestamp)); timestamp += 1
        for resource in range(image_count):
            rows.append(row("ImageReadyForState", f"screen= {screen} resource= image-{resource} success= 1", timestamp=timestamp)); timestamp += 1
        rows.append(row("ScenarioImagesTerminal", f"{identity} success= {image_count} failure= 0 thermal= nominal", timestamp=timestamp)); timestamp += 1
        rows.append(row("ImageMemorySample", f"{identity} index= {index} footprint_bytes= {100 + index} peak_bytes= {200 + index} thermal= nominal", timestamp=timestamp)); timestamp += 1
        rows.append(row(interval_name, event_type="End", timestamp=timestamp)); timestamp += 1
        rows.append(row("ImageMemoryIdleSample", f"{identity} index= {index} footprint_bytes= {90 + index} peak_bytes= {200 + index} thermal= nominal", timestamp=timestamp)); timestamp += 1
    rows.append(row("ImageMemorySeriesCompleted", f"{identity} sample_count= 7 thermal= nominal", timestamp=timestamp))
    return ("<trace-query-result><node>" + "".join(rows) + "</node></trace-query-result>").encode()


def server_metrics(run_id="run-1", image_count=6):
    target_resource = "trainer-profile-images" if image_count == 6 else "trainee-diet-image"
    requests = [
        {
            "kind": "image",
            "normalizedPath": f"/images/trainee-{index}.png",
            "resource": target_resource,
            "statusCode": 200,
            "aborted": False,
        }
        for index in range(1, image_count + 1)
    ]
    return {"runId": run_id, "requests": requests}


def source_identity():
    return {
        "appCommit": "app-commit",
        "serverBuild": "server-build",
        "fixtureDatasetSha256": f"sha256:{'f' * 64}",
        "profileExecutableDigest": "sha256:profile",
        "buildConfiguration": "Profile",
        "deviceModel": "iPhone 13 Pro",
        "osVersion": "iOS 26.5",
        "deviceIdentifierDigest": f"sha256:{'d' * 64}",
    }


def write_memory_summaries(
    base: Path,
    label: str,
    peak_offset: int = 0,
    *,
    screen="trainee-home",
    variant=None,
    run_id_prefix=None,
    positions=None,
):
    variants = {
        "A": "historical-baseline",
        "B": "existing-candidate",
        "C": "current-baseline",
        "D": "new-candidate",
    }
    variant = variant or variants[label]
    positions = positions or tuple(range(1, 6))
    for index in range(1, 6):
        position = positions[index - 1]
        sample_dir = base / f"{label}-{index:02d}"
        sample_dir.mkdir()
        run_id = (
            f"{MEMORY_COHORT}-p{position:02d}-{label.lower()}-a01"
            if run_id_prefix is None
            else (f"{run_id_prefix}-{index}" if run_id_prefix else "")
        )
        (sample_dir / "summary.json").write_text(
            json.dumps({
                "valid": True,
                "screen": screen,
                "variant": variant,
                "run_id": run_id,
                "terminal_sample_count": 7,
                "idle_sample_count": 7,
                "terminal_growth_bytes": index,
                "idle_growth_bytes": index,
                "terminal_ols_slope_bytes_per_reentry": index,
                "idle_ols_slope_bytes_per_reentry": index,
                "terminal_peak_bytes": 100 + index + peak_offset,
                "idle_peak_bytes": 90 + index + peak_offset,
                "peak_physical_footprint_bytes": 110 + index + peak_offset,
                "source": source_identity(),
            })
        )
        (sample_dir / "provenance-private.json").write_text(json.dumps({
            "trace_path_local": "/private/recording.trace",
            "sequence_position": position,
            "attempt": 1,
        }))


def memory_identity_args(sequence):
    args = ["--expected-cohort-id", MEMORY_COHORT]
    for label in sequence:
        args.extend(["--expected-sequence-label", label])
    return args


class TrainerHomeMemoryTraceTests(unittest.TestCase):
    def test_runner_rejects_repository_internal_private_output(self):
        runner = Path(__file__).with_name(
            "run_trainer_home_memory_automation.sh"
        )
        repository_root = Path(__file__).parent.parent
        with tempfile.TemporaryDirectory(
            dir=repository_root,
            prefix=".private-memory-output-",
        ) as output_dir, tempfile.TemporaryDirectory() as link_parent:
            linked_output = Path(link_parent) / "linked-output"
            linked_output.symlink_to(output_dir, target_is_directory=True)
            relative_output = Path("scripts") / ".." / Path(output_dir).name

            case_alias = Path(
                str(repository_root).replace("/Users/", "/users/", 1)
            ) / Path(output_dir).name

            for path in (output_dir, relative_output, linked_output, case_alias):
                with self.subTest(path=path):
                    result = subprocess.run(
                        [
                            str(runner),
                            "--server-url",
                            "http://127.0.0.1:1",
                            "--expected-server-build",
                            "0" * 40,
                            "--device-id",
                            "device",
                            "--xctrace-device",
                            "device",
                            "--device-model",
                            "iPhone 13 Pro",
                            "--os-version",
                            "iOS 26.5",
                            "--app-path",
                            "/missing-profile-app",
                            "--output-dir",
                            str(path),
                        ],
                        cwd=repository_root,
                        capture_output=True,
                        text=True,
                    )

                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn(
                        "private output directory must be outside the repository root",
                        result.stderr,
                    )

    def test_runner_allows_private_output_outside_repository(self):
        runner = Path(__file__).with_name(
            "run_trainer_home_memory_automation.sh"
        )
        with tempfile.TemporaryDirectory() as output_dir:
            result = subprocess.run(
                [
                    str(runner),
                    "--server-url",
                    "http://127.0.0.1:1",
                    "--expected-server-build",
                    "0" * 40,
                    "--device-id",
                    "device",
                    "--xctrace-device",
                    "device",
                    "--device-model",
                    "iPhone 13 Pro",
                    "--os-version",
                    "iOS 26.5",
                    "--app-path",
                    "/missing-profile-app",
                    "--output-dir",
                    output_dir,
                ],
                capture_output=True,
                text=True,
            )

        self.assertNotIn(
            "private output directory must be outside the repository root",
            result.stderr,
        )
        self.assertIn("Profile app not found", result.stderr)

    def test_runner_rejects_different_device_selectors(self):
        runner = Path(__file__).with_name(
            "run_trainer_home_memory_automation.sh"
        )
        with tempfile.TemporaryDirectory() as output_dir:
            result = subprocess.run(
                [
                    str(runner),
                    "--server-url",
                    "http://127.0.0.1:1",
                    "--expected-server-build",
                    "0" * 40,
                    "--device-id",
                    "device-a",
                    "--xctrace-device",
                    "device-b",
                    "--device-model",
                    "iPhone 13 Pro",
                    "--os-version",
                    "iOS 26.5",
                    "--app-path",
                    "/missing-profile-app",
                    "--output-dir",
                    output_dir,
                ],
                capture_output=True,
                text=True,
            )

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("same canonical device", result.stderr)

    def test_runner_resolves_and_uses_canonical_device_identity(self):
        runner = Path(__file__).with_name(
            "run_trainer_home_memory_automation.sh"
        ).read_text()

        self.assertIn("devicectl device info details", runner)
        self.assertIn(".result.hardwareProperties.udid", runner)
        self.assertIn('device_id="$canonical_device_id"', runner)
        self.assertIn(
            "printf '%s' \"$canonical_device_id\" | shasum -a 256",
            runner,
        )

    def test_xctrace_export_retries_timeout_before_success(self):
        timeout = subprocess.TimeoutExpired(["xcrun", "xctrace"], 120)
        success = subprocess.CompletedProcess(
            args=["xcrun", "xctrace"],
            returncode=0,
            stdout=b"<trace-query-result />",
            stderr=b"",
        )

        with patch.object(
            MODULE.subprocess,
            "run",
            side_effect=[timeout, success],
        ) as run, patch.object(MODULE.time, "sleep"):
            result = MODULE.export_signposts(Path("/tmp/fixture.trace"))

        self.assertEqual(result, success.stdout)
        self.assertEqual(run.call_count, 2)

    def test_runner_pins_server_persona_to_requested_screen(self):
        runner = Path(__file__).with_name("run_trainer_home_memory_automation.sh").read_text()

        self.assertIn('member_type="TRAINER"', runner)
        self.assertIn('member_type="TRAINEE"', runner)
        self.assertIn('memberType:$member_type', runner)
        self.assertIn('.scenario.memberType == $member_type', runner)

    def test_runner_supports_balanced_trainee_candidate_memory_comparison(self):
        runner = Path(__file__).with_name("run_trainer_home_memory_automation.sh").read_text()

        self.assertIn("--comparison implementation-history|cache-runtime", runner)
        self.assertIn('A) variant="cache-bypass"', runner)
        self.assertIn('B) variant="cache-enabled"', runner)
        self.assertIn("A=cache-bypass", runner)
        self.assertIn("B=cache-enabled", runner)
        self.assertIn("sequence=(C D D C D C C D C D)", runner)
        self.assertIn('D) variant="new-candidate"', runner)
        self.assertIn("accepted_d", runner)
        self.assertIn('--expected-cohort-id "$cohort"', runner)
        self.assertIn('--expected-sequence-label "$label"', runner)

    def test_formal_runner_requires_clean_source_and_records_attestation(self):
        runner = Path(__file__).with_name(
            "run_trainer_home_memory_automation.sh"
        ).read_text()

        self.assertIn("status --porcelain=v1 --untracked-files=all", runner)
        self.assertIn(
            'if [[ "$mode" == "formal" && "$clean_worktree_verified" != true ]]',
            runner,
        )
        self.assertIn(
            "formal collection requires a clean tracked and untracked source tree",
            runner,
        )
        self.assertIn("app_commit:$app_commit", runner)
        self.assertIn("repository_commit:$repository_commit", runner)
        self.assertIn("clean_worktree_verified:$clean_worktree_verified", runner)
        self.assertIn("Print :TNTSourceCommit", runner)
        self.assertIn(
            '[[ "$app_commit" == "$repository_commit" ]]',
            runner,
        )
        self.assertIn(
            "Profile app source commit does not match repository HEAD",
            runner,
        )

    def test_runner_preserves_guardrail_rejection_exit_code(self):
        runner = Path(__file__).with_name(
            "run_trainer_home_memory_automation.sh"
        ).read_text()

        self.assertIn(
            "if [[ $aggregate_rc -eq 2 ]]; then\n"
            "  exit 2\n"
            "fi",
            runner,
        )
        self.assertIn(
            '[[ $aggregate_rc -eq 0 ]] || fail "aggregation failed"',
            runner,
        )
        self.assertNotIn(
            '[[ $aggregate_rc -eq 0 || $aggregate_rc -eq 2 ]]',
            runner,
        )

    def test_memory_aggregator_cli_returns_zero_for_screening_complete(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            write_memory_summaries(base, "C")

            result = subprocess.run(
                [
                    "python3",
                    str(AGGREGATOR_SCRIPT),
                    "--base-dir",
                    str(base),
                    "--screen",
                    "trainee-home",
                    *memory_identity_args(tuple("CCCCC")),
                ],
                capture_output=True,
            )

        self.assertEqual(result.returncode, 0)

    def test_memory_aggregator_cli_returns_zero_for_adopt(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            write_memory_summaries(base, "C", positions=COMPARISON_POSITIONS["C"])
            write_memory_summaries(
                base,
                "D",
                peak_offset=1024,
                positions=COMPARISON_POSITIONS["D"],
            )

            result = subprocess.run(
                [
                    "python3",
                    str(AGGREGATOR_SCRIPT),
                    "--base-dir",
                    str(base),
                    "--screen",
                    "trainee-home",
                    *memory_identity_args(tuple("CDDCDCCDCD")),
                ],
                capture_output=True,
            )

        self.assertEqual(result.returncode, 0)

    def test_memory_aggregator_cli_returns_two_for_guardrail_rejection(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            write_memory_summaries(base, "C", positions=COMPARISON_POSITIONS["C"])
            write_memory_summaries(
                base,
                "D",
                peak_offset=20 * 1024 * 1024,
                positions=COMPARISON_POSITIONS["D"],
            )

            result = subprocess.run(
                [
                    "python3",
                    str(AGGREGATOR_SCRIPT),
                    "--base-dir",
                    str(base),
                    "--screen",
                    "trainee-home",
                ],
                capture_output=True,
            )

        self.assertEqual(result.returncode, 2)

    def test_memory_aggregator_cli_returns_one_for_invalid_cohort_identity(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            write_memory_summaries(base, "C", screen="trainer-home")

            result = subprocess.run(
                [
                    "python3",
                    str(AGGREGATOR_SCRIPT),
                    "--base-dir",
                    str(base),
                    "--screen",
                    "trainee-home",
                    "--expected-label-variant",
                    "C=current-baseline",
                    *memory_identity_args(tuple("CCCCC")),
                ],
                capture_output=True,
            )

        self.assertEqual(result.returncode, 1)

    def test_valid_series_passes_all_trace_and_server_contracts(self):
        result = MODULE.extract(valid_xml(), "trainer-home", "existing-candidate", "run-1", server_metrics())

        self.assertTrue(result["valid"])
        self.assertEqual(result["terminal_sample_count"], 7)
        self.assertEqual(result["idle_sample_count"], 7)
        self.assertEqual(result["image_ready_success_count"], 42)
        self.assertEqual(result["scenario_interval_begin_count"], 7)
        self.assertEqual(result["scenario_interval_end_count"], 7)

    def test_trainee_aggregator_seals_five_baseline_series(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            write_memory_summaries(base, "C")

            result = AGGREGATOR.aggregate(
                base,
                expected_count=5,
                screen="trainee-home",
                expected_cohort_id=MEMORY_COHORT,
                expected_sequence=tuple("CCCCC"),
            )

        self.assertEqual(result["screen"], "trainee-home")
        self.assertEqual(result["status"], "screening-complete")
        self.assertEqual(result["baseline"]["idle_growth_bytes"]["median"], 3)
        self.assertEqual(result["source_identity"], source_identity())
        self.assertEqual(result["label_variants"], {"C": "current-baseline"})

    def test_memory_aggregator_rejects_mixed_source_identity(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            write_memory_summaries(base, "C")
            summary_path = base / "C-01" / "summary.json"
            summary = json.loads(summary_path.read_text())
            summary["source"]["profileExecutableDigest"] = "sha256:other-profile"
            summary_path.write_text(json.dumps(summary))

            with self.assertRaisesRegex(
                ValueError,
                "source identities do not match",
            ):
                AGGREGATOR.aggregate(
                    base,
                    expected_count=5,
                    screen="trainee-home",
                    expected_cohort_id=MEMORY_COHORT,
                    expected_sequence=tuple("CCCCC"),
                )

    def test_memory_aggregator_rejects_incomplete_series_summary(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            write_memory_summaries(base, "C")
            summary_path = base / "C-01" / "summary.json"
            summary = json.loads(summary_path.read_text())
            summary["terminal_sample_count"] = 6
            summary_path.write_text(json.dumps(summary))

            with self.assertRaisesRegex(
                ValueError,
                "unexpected memory series length",
            ):
                AGGREGATOR.aggregate(
                    base,
                    expected_count=5,
                    screen="trainee-home",
                    expected_cohort_id=MEMORY_COHORT,
                    expected_sequence=tuple("CCCCC"),
                )

    def test_trainee_aggregator_compares_candidate_with_baseline_guardrails(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            for label, peak_offset in (("C", 0), ("D", 1024)):
                write_memory_summaries(
                    base,
                    label,
                    peak_offset,
                    positions=COMPARISON_POSITIONS[label],
                )

            result = AGGREGATOR.aggregate(
                base,
                expected_count=5,
                screen="trainee-home",
                expected_cohort_id=MEMORY_COHORT,
                expected_sequence=tuple("CDDCDCCDCD"),
            )

        self.assertEqual(result["screen"], "trainee-home")
        self.assertEqual(result["status"], "adopt")
        self.assertTrue(all(result["checks"].values()))
        self.assertEqual(result["confirmation_order"], ["ABBA", "BAAB", "AB"])
        self.assertEqual(
            result["label_variants"],
            {
                "C": "current-baseline",
                "D": "new-candidate",
            },
        )

    def test_memory_aggregator_accepts_cache_runtime_mapping_for_trainee(self):
        positions = {
            "A": COMPARISON_POSITIONS["C"],
            "B": COMPARISON_POSITIONS["D"],
        }
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            write_memory_summaries(
                base,
                "A",
                variant="cache-bypass",
                positions=positions["A"],
            )
            write_memory_summaries(
                base,
                "B",
                peak_offset=1024,
                variant="cache-enabled",
                positions=positions["B"],
            )

            result = AGGREGATOR.aggregate(
                base,
                expected_count=5,
                screen="trainee-home",
                expected_label_variants={
                    "A": "cache-bypass",
                    "B": "cache-enabled",
                },
                expected_cohort_id=MEMORY_COHORT,
                expected_sequence=tuple("ABBABAABAB"),
            )

        self.assertEqual(result["status"], "adopt")
        self.assertEqual(result["screen"], "trainee-home")
        self.assertEqual(result["samples_per_variant"], 5)
        self.assertEqual(
            result["source_identity"]["fixtureDatasetSha256"],
            source_identity()["fixtureDatasetSha256"],
        )
        self.assertNotIn("fixtureManifest", result["source_identity"])

    def test_memory_aggregator_rejects_reversed_label_mapping_order(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            for label, peak_offset in (("C", 0), ("D", 1024)):
                write_memory_summaries(
                    base,
                    label,
                    peak_offset,
                    positions=COMPARISON_POSITIONS[label],
                )

            with self.assertRaisesRegex(ValueError, "mapping order"):
                AGGREGATOR.aggregate(
                    base,
                    expected_count=5,
                    screen="trainee-home",
                    expected_label_variants={
                        "D": "new-candidate",
                        "C": "current-baseline",
                    },
                    expected_cohort_id=MEMORY_COHORT,
                    expected_sequence=tuple("CDDCDCCDCD"),
                )

    def test_memory_aggregator_rejects_every_malformed_required_metric(self):
        missing = object()
        malformed_values = (missing, None, "1", True, float("nan"), float("inf"))
        metrics = (
            "terminal_growth_bytes",
            "idle_growth_bytes",
            "terminal_ols_slope_bytes_per_reentry",
            "idle_ols_slope_bytes_per_reentry",
            "terminal_peak_bytes",
            "idle_peak_bytes",
            "peak_physical_footprint_bytes",
        )
        for metric in metrics:
            for malformed in malformed_values:
                with (
                    self.subTest(metric=metric, malformed=repr(malformed)),
                    tempfile.TemporaryDirectory() as directory,
                ):
                    base = Path(directory)
                    write_memory_summaries(base, "C")
                    summary_path = base / "C-01" / "summary.json"
                    summary = json.loads(summary_path.read_text())
                    if malformed is missing:
                        summary.pop(metric)
                    else:
                        summary[metric] = malformed
                    summary_path.write_text(json.dumps(summary))

                    with self.assertRaisesRegex(ValueError, metric):
                        AGGREGATOR.aggregate(
                            base,
                            expected_count=5,
                            screen="trainee-home",
                            expected_cohort_id=MEMORY_COHORT,
                            expected_sequence=tuple("CCCCC"),
                        )

    def test_memory_aggregator_rejects_negative_peak_metrics(self):
        for metric in (
            "terminal_peak_bytes",
            "idle_peak_bytes",
            "peak_physical_footprint_bytes",
        ):
            with self.subTest(metric=metric), tempfile.TemporaryDirectory() as directory:
                base = Path(directory)
                write_memory_summaries(base, "C")
                summary_path = base / "C-01" / "summary.json"
                summary = json.loads(summary_path.read_text())
                summary[metric] = -1
                summary_path.write_text(json.dumps(summary))

                with self.assertRaisesRegex(ValueError, metric):
                    AGGREGATOR.aggregate(
                        base,
                        expected_count=5,
                        screen="trainee-home",
                        expected_cohort_id=MEMORY_COHORT,
                        expected_sequence=tuple("CCCCC"),
                    )

    def test_memory_aggregator_rejects_screen_variant_run_and_label_mismatches(self):
        cases = (
            {"screen": "trainer-home"},
            {"variant": "new-candidate"},
            {"run_id_prefix": ""},
        )
        for mutation in cases:
            with self.subTest(mutation=mutation), tempfile.TemporaryDirectory() as directory:
                base = Path(directory)
                write_memory_summaries(base, "C", **mutation)

                with self.assertRaises(ValueError):
                    AGGREGATOR.aggregate(
                        base,
                        expected_count=5,
                        screen="trainee-home",
                        expected_label_variants={"C": "current-baseline"},
                        expected_cohort_id=MEMORY_COHORT,
                        expected_sequence=tuple("CCCCC"),
                    )

    def test_memory_aggregator_rejects_duplicate_run_id_and_unexpected_directory(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            write_memory_summaries(base, "C", run_id_prefix="same")
            for path in sorted(base.glob("C-*/summary.json")):
                sample = json.loads(path.read_text())
                sample["run_id"] = "duplicate-run"
                path.write_text(json.dumps(sample))

            with self.assertRaises(ValueError):
                AGGREGATOR.aggregate(
                    base,
                    expected_count=5,
                    screen="trainee-home",
                    expected_label_variants={"C": "current-baseline"},
                    expected_cohort_id=MEMORY_COHORT,
                    expected_sequence=tuple("CCCCC"),
                )

    def test_memory_aggregator_rejects_wrong_cohort_swapped_position_label_and_missing_sequence(self):
        mutations = (
            {
                "run_id": "trainee-home-memory-formal-20260415-120001-p01-c-a01",
                "position": 1,
                "sequence": tuple("CCCCC"),
            },
            {
                "run_id": f"{MEMORY_COHORT}-p02-c-a01",
                "position": 2,
                "sequence": tuple("CCCCC"),
            },
            {
                "run_id": f"{MEMORY_COHORT}-p01-d-a01",
                "position": 1,
                "sequence": tuple("CCCCC"),
            },
            {
                "run_id": f"{MEMORY_COHORT}-p01-c-a01",
                "position": 1,
                "sequence": None,
            },
        )
        for mutation in mutations:
            with self.subTest(mutation=mutation), tempfile.TemporaryDirectory() as directory:
                base = Path(directory)
                write_memory_summaries(base, "C")
                summary_path = base / "C-01" / "summary.json"
                summary = json.loads(summary_path.read_text())
                summary["run_id"] = mutation["run_id"]
                summary_path.write_text(json.dumps(summary))
                provenance_path = base / "C-01" / "provenance-private.json"
                provenance = json.loads(provenance_path.read_text())
                provenance["sequence_position"] = mutation["position"]
                provenance_path.write_text(json.dumps(provenance))

                with self.assertRaises(ValueError):
                    AGGREGATOR.aggregate(
                        base,
                        expected_count=5,
                        screen="trainee-home",
                        expected_label_variants={"C": "current-baseline"},
                        expected_cohort_id=MEMORY_COHORT,
                        expected_sequence=mutation["sequence"],
                    )

        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            write_memory_summaries(base, "C")
            unexpected = base / "D-01"
            unexpected.mkdir()
            (unexpected / "summary.json").write_text("{}")

            with self.assertRaisesRegex(ValueError, "sample directories"):
                AGGREGATOR.aggregate(
                    base,
                    expected_count=5,
                    screen="trainee-home",
                    expected_label_variants={"C": "current-baseline"},
                    expected_cohort_id=MEMORY_COHORT,
                    expected_sequence=tuple("CCCCC"),
                )

    def test_identity_and_thermal_mismatch_invalidate_series(self):
        xml = valid_xml().replace(b"thermal= nominal", b"thermal= serious", 1)
        result = MODULE.extract(xml, "trainer-home", "historical-baseline", "run-1", server_metrics())

        self.assertFalse(result["valid"])
        self.assertIn("trace screen, variant, or run identity mismatch", result["invalid_reasons"])
        self.assertIn("thermal state is not nominal or fair", result["invalid_reasons"])

    def test_misordered_scenario_boundaries_invalidate_series(self):
        xml = valid_xml()
        first_begin = xml.find(b'event-type fmt="Begin"')
        xml = (
            xml[:first_begin]
            + xml[first_begin:].replace(
                b'event-type fmt="Begin"',
                b'event-type fmt="End"',
                1,
            )
        )
        next_end = xml.find(b'event-type fmt="End"', first_begin + 1)
        xml = (
            xml[:next_end]
            + xml[next_end:].replace(
                b'event-type fmt="End"',
                b'event-type fmt="Begin"',
                1,
            )
        )

        result = MODULE.extract(
            xml,
            "trainer-home",
            "existing-candidate",
            "run-1",
            server_metrics(),
        )

        self.assertFalse(result["valid"])
        self.assertIn(
            "scenario interval boundaries are misordered or unclosed",
            result["invalid_reasons"],
        )

    def test_server_error_invalidates_series(self):
        metrics = server_metrics()
        metrics["requests"][0]["statusCode"] = 500
        result = MODULE.extract(valid_xml(), "trainer-home", "existing-candidate", "run-1", metrics)

        self.assertFalse(result["valid"])
        self.assertIn("server request error or abort detected", result["invalid_reasons"])

    def test_missing_image_identity_invalidates_server_contract(self):
        metrics = server_metrics()
        metrics["requests"][0].pop("normalizedPath")

        result = MODULE.extract(
            valid_xml(),
            "trainer-home",
            "existing-candidate",
            "run-1",
            metrics,
        )

        self.assertFalse(result["valid"])
        self.assertIn(
            "server image identity is missing or blank",
            result["invalid_reasons"],
        )

    def test_trainee_series_uses_three_image_and_trainee_interval_contract(self):
        metrics = server_metrics(image_count=3)
        metrics["requests"].append({
            "kind": "image",
            "normalizedPath": "/images/member-profile.png",
            "resource": "member-profile-image",
            "statusCode": 200,
            "aborted": False,
        })
        result = MODULE.extract(
            valid_xml(
                screen="trainee-home",
                variant="current-baseline",
                image_count=3,
            ),
            "trainee-home",
            "current-baseline",
            "run-1",
            metrics,
        )

        self.assertTrue(result["valid"])
        self.assertEqual(result["image_ready_success_count"], 21)
        self.assertEqual(result["scenario_interval_begin_count"], 7)
        self.assertEqual(result["scenario_interval_end_count"], 7)


if __name__ == "__main__":
    unittest.main()
