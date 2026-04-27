#!/usr/bin/env python3

import importlib.util
import json
import re
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path
from unittest.mock import patch


SCRIPT_DIR = Path(__file__).parent


def load(name):
    path = SCRIPT_DIR / name
    spec = importlib.util.spec_from_file_location(path.stem, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


EXTRACTOR = load("extract_image_responsiveness_trace.py")
AGGREGATOR = load("aggregate_image_responsiveness_samples.py")
RESPONSIVENESS_PILOT_COHORT = "trainee-home-responsiveness-pilot-20260415-120000"
RESPONSIVENESS_FORMAL_COHORT = "trainee-home-responsiveness-formal-20260415-120000"


def table(schema, columns, rows):
    header = "".join(
        f"<col><mnemonic>{column}</mnemonic></col>" for column in columns
    )
    body = "".join(
        "<row>"
        + "".join(f'<cell fmt="{value}">{raw}</cell>' for value, raw in row)
        + "</row>"
        for row in rows
    )
    return (
        f'<trace-query-result><node><schema name="{schema}">{header}</schema>'
        f"{body}</node></trace-query-result>"
    ).encode()


def signpost_exports(screen="trainee-home", variant="current-baseline", run_id="run-1"):
    columns = ["time", "event-type", "subsystem", "category", "name", "identifier", "message"]
    rows = []
    timestamp = 1_000_000
    scenario_name = "TrainerImageScenario" if screen == "trainer-home" else "TraineeImageScenario"
    expected = 6 if screen == "trainer-home" else 3
    for scenario in range(2):
        if scenario == 1:
            semantic_scenario_names = (
                ("trainer-home-domain", "trainer-home-profile-image")
                if screen == "trainer-home"
                else ("trainee-home-diet-image",)
            )
            for semantic_scenario in semantic_scenario_names:
                rows.append([
                    (str(timestamp), str(timestamp)), ("Event", ""),
                    (EXTRACTOR.SUBSYSTEM, ""), (EXTRACTOR.CATEGORY, ""),
                    ("PerformanceSemanticMarker", ""), ("", ""),
                    (
                        f"marker= action_begin scenario= {semantic_scenario} "
                        f"variant= {variant} run_id= {run_id}",
                        "",
                    ),
                ])
                timestamp += 1_000_000
        identifier = f"scenario-{scenario}"
        rows.append([
            (str(timestamp), str(timestamp)), ("Begin", ""), (EXTRACTOR.SUBSYSTEM, ""),
            (EXTRACTOR.CATEGORY, ""), (scenario_name, ""), (identifier, ""), ("", ""),
        ])
        timestamp += 1_000_000
        if scenario == 1 and screen == "trainer-home":
            rows.append([
                (str(timestamp), str(timestamp)), ("Event", ""),
                (EXTRACTOR.SUBSYSTEM, ""), (EXTRACTOR.CATEGORY, ""),
                ("PerformanceSemanticMarker", ""), ("", ""),
                (
                    "marker= domain_ready scenario= trainer-home-domain "
                    f"variant= {variant} run_id= {run_id}",
                    "",
                ),
            ])
            timestamp += 1_000_000
            repository_outcome = (
                "bypass" if variant == "cache-bypass" else "fresh_hit"
            )
            rows.append([
                (str(timestamp), str(timestamp)), ("Event", ""),
                (EXTRACTOR.SUBSYSTEM, ""), (EXTRACTOR.CATEGORY, ""),
                ("RepositoryCacheOutcome", ""), ("", ""),
                (
                    "repository= TrainerRepository "
                    "cache_key= trainer.date_session_list "
                    f"outcome= {repository_outcome} run_id= {run_id}",
                    "",
                ),
            ])
            timestamp += 1_000_000
        for image in range(expected):
            rows.append([
                (str(timestamp), str(timestamp)), ("Event", ""), (EXTRACTOR.SUBSYSTEM, ""),
                (EXTRACTOR.CATEGORY, ""), ("ImageReadyForState", ""), ("", ""),
                (f"screen= {screen} resource= image-{image} success= 1", ""),
            ])
            timestamp += 1_000_000
            if scenario == 1:
                image_event = (
                    "image.cache.hit"
                    if variant == "cache-enabled"
                    else "image.request.success"
                )
                image_source = (
                    "memory" if variant == "cache-enabled" else "network"
                )
                rows.append([
                    (str(timestamp), str(timestamp)), ("Event", ""),
                    (EXTRACTOR.SUBSYSTEM, ""), (EXTRACTOR.CATEGORY, ""),
                    ("RemoteImageCacheOutcome", ""), ("", ""),
                    (
                        f"event= {image_event} source= {image_source} "
                        f"resource= image-{image} "
                        f"run_id= {run_id}",
                        "",
                    ),
                ])
                timestamp += 1_000_000
        rows.append([
            (str(timestamp), str(timestamp)), ("Event", ""), (EXTRACTOR.SUBSYSTEM, ""),
            (EXTRACTOR.CATEGORY, ""), ("ScenarioImagesTerminal", ""), ("", ""),
            (
                f"screen= {screen} variant= {variant} run_id= {run_id} "
                f"success= {expected} failure= 0 thermal= nominal",
                "",
            ),
        ])
        timestamp += 1_000_000
        rows.append([
            (str(timestamp), str(timestamp)), ("End", ""), (EXTRACTOR.SUBSYSTEM, ""),
            (EXTRACTOR.CATEGORY, ""), (scenario_name, ""), (identifier, ""), ("", ""),
        ])
        timestamp += 1_000_000
        if scenario == 1:
            image_semantic_scenario = (
                "trainer-home-profile-image"
                if screen == "trainer-home"
                else "trainee-home-diet-image"
            )
            rows.append([
                (str(timestamp), str(timestamp)), ("Event", ""),
                (EXTRACTOR.SUBSYSTEM, ""), (EXTRACTOR.CATEGORY, ""),
                ("PerformanceSemanticMarker", ""), ("", ""),
                (
                    f"marker= image_success_terminal scenario= {image_semantic_scenario} "
                    f"variant= {variant} run_id= {run_id}",
                    "",
                ),
            ])
            timestamp += 1_000_000
            view_scenarios = (
                ("trainer-home-domain", "trainer-home-profile-image")
                if screen == "trainer-home"
                else ("trainee-home-diet-image",)
            )
            for semantic_scenario in view_scenarios:
                rows.append([
                    (str(timestamp), str(timestamp)), ("Event", ""),
                    (EXTRACTOR.SUBSYSTEM, ""), (EXTRACTOR.CATEGORY, ""),
                    ("PerformanceSemanticMarker", ""), ("", ""),
                    (
                        f"marker= view_presented scenario= {semantic_scenario} "
                        f"variant= {variant} run_id= {run_id}",
                        "",
                    ),
                ])
                timestamp += 1_000_000

    for scroll in range(2):
        identifier = f"scroll-{scroll}"
        rows.append([
            (str(timestamp), str(timestamp)), ("Begin", ""), (EXTRACTOR.SUBSYSTEM, ""),
            (EXTRACTOR.CATEGORY, ""), ("ImageListScroll", ""), (identifier, ""), ("", ""),
        ])
        timestamp += 500_000_000
        rows.append([
            (str(timestamp), str(timestamp)), ("End", ""), (EXTRACTOR.SUBSYSTEM, ""),
            (EXTRACTOR.CATEGORY, ""), ("ImageListScroll", ""), (identifier, ""), ("", ""),
        ])
        timestamp += 1_000_000
    rows.append([
        (str(timestamp), str(timestamp)), ("Event", ""), (EXTRACTOR.SUBSYSTEM, ""),
        (EXTRACTOR.CATEGORY, ""), ("ImageResponsivenessAutomationCompleted", ""), ("", ""),
        (f"screen= {screen} variant= {variant} run_id= {run_id} thermal= nominal", ""),
    ])

    hitches = table("hitches", ["start", "duration", "process"], [])
    thermal = table(
        "device-thermal-state-intervals",
        ["thermal-state"],
        [[("Nominal", "")]],
    )
    return {
        "os-signpost": table("os-signpost", columns, rows),
        "hitches": hitches,
        "device-thermal-state-intervals": thermal,
    }


def metadata(screen="trainee-home", variant="current-baseline", run_id="run-1"):
    return {
        "screen": screen,
        "variant": variant,
        "cacheState": "same-session-warm",
        "measurementFamily": "responsiveness-network",
        "experimentBlockId": "block-1",
        "runId": run_id,
        "selectedScenarioOrdinal": 2,
        "expectedScenarioIntervals": 2,
        "expectedScrollIntervals": 2,
        "requireAutomationCompletion": True,
        "requireTraceIdentity": True,
        "source": {"buildConfiguration": "Profile"},
    }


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


def metrics(
    screen="trainee-home",
    run_id="run-1",
    waves=1,
    variant="current-baseline",
):
    expected = 6 if screen == "trainer-home" else 3
    target_resource = "trainer-profile-images" if screen == "trainer-home" else "trainee-diet-image"
    requests = []
    for wave in range(waves):
        for index in range(expected):
            requests.append({
                "kind": "image",
                "normalizedPath": f"/images/item-{index}.png",
                "resource": target_resource,
                "statusCode": 200,
                "aborted": False,
                "startedAt": f"2026-04-15T10:00:0{wave * 2}.{index:03d}Z",
            })
    if screen == "trainer-home":
        requests.append({
            "kind": "api",
            "route": "GET /trainers/lessons/:date",
            "phase": "cold",
            "responseBytes": 500,
            "statusCode": 200,
            "aborted": False,
        })
        if variant == "cache-bypass":
            requests.append({
                "kind": "api",
                "route": "GET /trainers/lessons/:date",
                "phase": "cold",
                "responseBytes": 500,
                "statusCode": 200,
                "aborted": False,
            })
    return {
        "runId": run_id,
        "requests": requests,
    }


class ImageResponsivenessAutomationTests(unittest.TestCase):
    @staticmethod
    def write_aggregate_sample(
        base,
        directory,
        *,
        variant="current-baseline",
        cache_state="cold",
        run_id=f"{RESPONSIVENESS_PILOT_COHORT}-p01-c-a01",
        screen="trainee-home",
    ):
        sample_dir = base / directory
        sample_dir.mkdir(exist_ok=True)
        filename = "cold.json" if cache_state == "cold" else "warm.json"
        (sample_dir / filename).write_text(json.dumps({
            "valid": True,
            "screen": screen,
            "variant": variant,
            "cache_state": cache_state,
            "run_id": run_id,
            "scenario_images_terminal_ms": 100,
            "hitch_ms_per_s": 0,
            "origin_request_count": 3,
            "image_task_count": 3,
            "image_materialization_total_ms": 10,
            "source": source_identity(),
        }))
        match = re.fullmatch(r".+-p(\d{2})-[a-d]-a(\d{2})", run_id)
        if match is not None:
            (sample_dir / "provenance-private.json").write_text(json.dumps({
                "trace_path_local": "/private/recording.trace",
                "sequence_position": int(match.group(1)),
                "attempt": int(match.group(2)),
            }))

    def test_runner_rejects_repository_internal_private_output(self):
        runner = SCRIPT_DIR / "run_image_responsiveness_automation.sh"
        repository_root = SCRIPT_DIR.parent
        with tempfile.TemporaryDirectory(
            dir=repository_root,
            prefix=".private-responsiveness-output-",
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
                            "--screen",
                            "trainer-home",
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
        runner = SCRIPT_DIR / "run_image_responsiveness_automation.sh"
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
                    "--screen",
                    "trainer-home",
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
        runner = SCRIPT_DIR / "run_image_responsiveness_automation.sh"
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
                    "--screen",
                    "trainer-home",
                ],
                capture_output=True,
                text=True,
            )

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("same canonical device", result.stderr)

    def test_runner_resolves_and_uses_canonical_device_identity(self):
        runner = (
            SCRIPT_DIR / "run_image_responsiveness_automation.sh"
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
            EXTRACTOR.subprocess,
            "run",
            side_effect=[timeout, success],
        ) as run, patch.object(EXTRACTOR.time, "sleep"):
            result = EXTRACTOR.export_schema(
                Path("/tmp/fixture.trace"),
                1,
                "os-signpost",
            )

        self.assertEqual(result, success.stdout)
        self.assertEqual(run.call_count, 2)

    def test_runner_pins_server_persona_to_requested_screen(self):
        runner = (SCRIPT_DIR / "run_image_responsiveness_automation.sh").read_text()

        self.assertIn('member_type="TRAINER"', runner)
        self.assertIn('member_type="TRAINEE"', runner)
        self.assertIn('memberType:$member_type', runner)
        self.assertIn('.scenario.memberType == $member_type', runner)

    def test_runner_pins_exact_responsiveness_variants_for_aggregation(self):
        runner = (SCRIPT_DIR / "run_image_responsiveness_automation.sh").read_text()

        self.assertIn("--comparison implementation-history|cache-runtime", runner)
        self.assertIn('A) variant="cache-bypass"', runner)
        self.assertIn('B) variant="cache-enabled"', runner)
        self.assertIn('--expected-variant "cache-bypass"', runner)
        self.assertIn('--expected-variant "cache-enabled"', runner)
        self.assertIn('--expected-variant "historical-baseline"', runner)
        self.assertIn('--expected-variant "existing-candidate"', runner)
        self.assertIn('--expected-variant "current-baseline"', runner)
        self.assertIn('--expected-variant "new-candidate"', runner)
        self.assertIn(
            '--env "TNT_IMAGE_PERFORMANCE_VARIANT=$variant"',
            runner,
        )

    def test_runner_supports_balanced_trainee_candidate_confirmation(self):
        runner = (SCRIPT_DIR / "run_image_responsiveness_automation.sh").read_text()

        self.assertIn("sequence=(C D D C D C C D C D D C)", runner)
        self.assertIn('D) variant="new-candidate"', runner)
        self.assertIn("accepted_d", runner)
        self.assertIn('--expected-cohort-id "$cohort"', runner)
        self.assertIn('--expected-sequence-label "$label"', runner)

    def test_formal_runner_requires_clean_source_and_records_attestation(self):
        runner = (SCRIPT_DIR / "run_image_responsiveness_automation.sh").read_text()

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

    def test_warm_trace_passes_identity_scroll_thermal_and_server_contracts(self):
        result = EXTRACTOR.extract(
            signpost_exports(),
            metadata(),
            metrics(),
        )

        self.assertTrue(result["valid"])
        self.assertEqual(result["scenario_interval_count"], 2)
        self.assertEqual(result["image_ready_event_count"], 3)
        self.assertEqual(result["scroll_interval_count"], 2)
        self.assertEqual(result["hitch_ms_per_s"], 0)
        self.assertEqual(result["origin_request_count"], 0)
        self.assertEqual(result["action_to_image_success_terminal_ms"], 10)
        self.assertEqual(result["action_to_view_presented_ms"], 11)
        self.assertEqual(
            result["semantic_scenarios"]["trainee-home-diet-image"][
                "marker_counts"
            ],
            {
                "action_begin": 1,
                "image_success_terminal": 1,
                "view_presented": 1,
            },
        )

    def test_warm_trace_accepts_real_device_semantic_signpost_name(self):
        exports = signpost_exports()
        exports["os-signpost"] = exports["os-signpost"].replace(
            b"PerformanceSemanticMarker",
            b"marker=%{public}@",
        )

        result = EXTRACTOR.extract(
            exports,
            metadata(),
            metrics(),
        )

        self.assertTrue(result["valid"], result["invalid_reasons"])
        self.assertEqual(
            result["semantic_scenarios"]["trainee-home-diet-image"][
                "marker_counts"
            ],
            {
                "action_begin": 1,
                "image_success_terminal": 1,
                "view_presented": 1,
            },
        )

    def test_warm_trace_ignores_unmeasured_image_cache_outcome(self):
        exports = signpost_exports()
        root = ET.fromstring(exports["os-signpost"])
        node = root.find(".//node")
        outcome_row = next(
            row
            for row in node.findall("row")
            if any(cell.get("fmt") == "RemoteImageCacheOutcome" for cell in row)
            and any("resource= image-0" in cell.get("fmt", "") for cell in row)
        )
        unrelated_outcome = ET.fromstring(ET.tostring(outcome_row))
        for cell in unrelated_outcome:
            if "resource= image-0" in cell.get("fmt", ""):
                cell.set(
                    "fmt",
                    cell.get("fmt", "").replace(
                        "resource= image-0",
                        "resource= missing",
                    ),
                )
        node.append(unrelated_outcome)
        exports["os-signpost"] = ET.tostring(root)

        result = EXTRACTOR.extract(exports, metadata(), metrics())

        self.assertTrue(result["valid"], result["invalid_reasons"])
        self.assertEqual(result["image_cache_outcome_count"], 3)

    def test_trainer_warm_trace_extracts_domain_and_image_semantics(self):
        result = EXTRACTOR.extract(
            signpost_exports(
                screen="trainer-home",
                variant="cache-enabled",
                run_id="trainer-run",
            ),
            metadata(
                screen="trainer-home",
                variant="cache-enabled",
                run_id="trainer-run",
            ),
            metrics(
                screen="trainer-home",
                run_id="trainer-run",
                variant="cache-enabled",
            ),
        )

        self.assertTrue(result["valid"], result["invalid_reasons"])
        self.assertEqual(result["trainer_domain_action_to_ready_ms"], 3)
        self.assertEqual(
            result["trainer_domain_action_to_view_presented_ms"],
            20,
        )
        self.assertEqual(result["action_to_image_success_terminal_ms"], 18)
        self.assertEqual(result["action_to_view_presented_ms"], 20)
        self.assertEqual(
            result["trainer_domain_repository_outcomes"],
            ["fresh_hit"],
        )
        self.assertEqual(result["trainer_domain_api_origin_request_count"], 0)
        self.assertEqual(result["image_cache_source"], "memory")

    def test_trainer_bypass_counts_second_same_phase_request_as_warm_origin(self):
        result = EXTRACTOR.extract(
            signpost_exports(
                screen="trainer-home",
                variant="cache-bypass",
                run_id="trainer-bypass-run",
            ),
            metadata(
                screen="trainer-home",
                variant="cache-bypass",
                run_id="trainer-bypass-run",
            ),
            metrics(
                screen="trainer-home",
                run_id="trainer-bypass-run",
                waves=2,
                variant="cache-bypass",
            ),
        )

        self.assertTrue(result["valid"], result["invalid_reasons"])
        self.assertEqual(result["trainer_domain_api_origin_request_count"], 1)
        self.assertEqual(result["trainer_domain_api_response_bytes"], 500)

    def test_cache_bypass_requires_exact_warm_origin_request_count(self):
        result = EXTRACTOR.extract(
            signpost_exports(variant="cache-bypass"),
            metadata(variant="cache-bypass"),
            metrics(waves=2),
        )

        self.assertTrue(result["valid"], result["invalid_reasons"])
        self.assertEqual(result["origin_request_count"], 3)

        invalid = EXTRACTOR.extract(
            signpost_exports(variant="cache-bypass"),
            metadata(variant="cache-bypass"),
            metrics(waves=1),
        )

        self.assertFalse(invalid["valid"])
        self.assertIn(
            "selected image origin request count is 0, expected 3",
            invalid["invalid_reasons"],
        )

    def test_cache_enabled_cold_warmup_does_not_apply_warm_cache_contract(self):
        cold_metadata = metadata(variant="cache-enabled")
        cold_metadata.update({
            "cacheState": "cold",
            "selectedScenarioOrdinal": 1,
            "expectedScrollIntervals": 0,
            "requireSemanticMarkers": False,
        })

        result = EXTRACTOR.extract(
            signpost_exports(variant="cache-enabled"),
            cold_metadata,
            metrics(variant="cache-enabled"),
        )

        self.assertTrue(result["valid"], result["invalid_reasons"])
        self.assertIsNone(result["image_cache_source"])

    def test_missing_or_duplicate_warm_semantic_marker_is_invalid(self):
        exports = signpost_exports()
        root = ET.fromstring(exports["os-signpost"])
        node = root.find(".//node")
        semantic_rows = [
            row
            for row in node.findall("row")
            if any(
                cell.get("fmt") == "PerformanceSemanticMarker"
                for cell in row
            )
        ]
        image_terminal = next(
            row
            for row in semantic_rows
            if any(
                "marker= image_success_terminal" in cell.get("fmt", "")
                for cell in row
            )
        )
        node.append(ET.fromstring(ET.tostring(image_terminal)))
        view_row = next(
            row
            for row in semantic_rows
            if any(
                "marker= view_presented" in cell.get("fmt", "")
                for cell in row
            )
        )
        node.remove(view_row)
        exports["os-signpost"] = ET.tostring(root)

        result = EXTRACTOR.extract(exports, metadata(), metrics())

        self.assertFalse(result["valid"])
        self.assertIn(
            "semantic marker counts are invalid for trainee-home-diet-image",
            result["invalid_reasons"],
        )

    def test_missing_completion_and_wrong_identity_are_invalid(self):
        broken = metadata(variant="existing-candidate")
        exports = signpost_exports()
        exports["os-signpost"] = exports["os-signpost"].replace(
            b"ImageResponsivenessAutomationCompleted",
            b"OtherEvent",
        )

        result = EXTRACTOR.extract(exports, broken, metrics())

        self.assertFalse(result["valid"])
        self.assertIn(
            "trace screen, variant, or run identity mismatch",
            result["invalid_reasons"],
        )
        self.assertIn(
            "missing responsiveness automation completion event",
            result["invalid_reasons"],
        )

    def test_duplicate_terminal_event_invalidates_selected_scenario(self):
        exports = signpost_exports()
        root = ET.fromstring(exports["os-signpost"])
        node = root.find(".//node")
        terminal_rows = [
            row
            for row in node.findall("row")
            if any(cell.get("fmt") == "ScenarioImagesTerminal" for cell in row)
        ]
        node.append(ET.fromstring(ET.tostring(terminal_rows[1])))
        exports["os-signpost"] = ET.tostring(root)

        result = EXTRACTOR.extract(exports, metadata(), metrics())

        self.assertFalse(result["valid"])
        self.assertIn(
            "ScenarioImagesTerminal event count is 2, expected 1",
            result["invalid_reasons"],
        )

    def test_dangling_scenario_begin_invalidates_trace(self):
        exports = signpost_exports()
        root = ET.fromstring(exports["os-signpost"])
        node = root.find(".//node")
        begin_row = next(
            row
            for row in node.findall("row")
            if any(cell.get("fmt") == "TraineeImageScenario" for cell in row)
            and any(cell.get("fmt") == "Begin" for cell in row)
        )
        dangling = ET.fromstring(ET.tostring(begin_row))
        for cell in dangling:
            if cell.get("fmt") == "scenario-0":
                cell.set("fmt", "dangling-scenario")
        node.append(dangling)
        exports["os-signpost"] = ET.tostring(root)

        result = EXTRACTOR.extract(exports, metadata(), metrics())

        self.assertFalse(result["valid"])
        self.assertIn(
            "scenario intervals contain unmatched or duplicate boundaries",
            result["invalid_reasons"],
        )

    def test_missing_thermal_evidence_invalidates_trace(self):
        exports = signpost_exports()
        exports["device-thermal-state-intervals"] = table(
            "device-thermal-state-intervals",
            ["thermal-state"],
            [],
        )

        result = EXTRACTOR.extract(exports, metadata(), metrics())

        self.assertFalse(result["valid"])
        self.assertIn("thermal evidence is missing", result["invalid_reasons"])

    def test_serious_terminal_thermal_state_invalidates_trace(self):
        exports = signpost_exports()
        exports["os-signpost"] = exports["os-signpost"].replace(
            b"thermal= nominal",
            b"thermal= serious",
        )

        result = EXTRACTOR.extract(exports, metadata(), metrics())

        self.assertFalse(result["valid"])
        self.assertIn(
            "trace thermal state is not nominal or fair",
            result["invalid_reasons"],
        )

    def test_missing_image_identity_invalidates_server_contract(self):
        server_metrics = metrics()
        server_metrics["requests"][0].pop("normalizedPath")

        result = EXTRACTOR.extract(
            signpost_exports(),
            metadata(),
            server_metrics,
        )

        self.assertFalse(result["valid"])
        self.assertIn(
            "server image identity is missing or blank",
            result["invalid_reasons"],
        )

    def test_aggregator_groups_cold_and_warm_samples(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            for index in range(2):
                sample_dir = base / f"C-{index + 1:02d}"
                sample_dir.mkdir()
                for cache_state, filename in (("cold", "cold.json"), ("same-session-warm", "warm.json")):
                    (sample_dir / filename).write_text(json.dumps({
                        "valid": True,
                        "screen": "trainee-home",
                        "variant": "current-baseline",
                        "cache_state": cache_state,
                        "run_id": f"run-{index}",
                        "scenario_images_terminal_ms": 100 + index,
                        "hitch_ms_per_s": 0,
                        "origin_request_count": 3,
                        "image_task_count": 3,
                        "image_materialization_total_ms": 10,
                    }))

            result = AGGREGATOR.aggregate(base)

        self.assertEqual(result["valid_sample_count"], 4)
        self.assertEqual(len(result["groups"]), 2)
        self.assertTrue(all(group["valid_sample_count"] == 2 for group in result["groups"]))

    def test_aggregator_marks_missing_warm_group_incomplete(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            sample_dir = base / "C-01"
            sample_dir.mkdir()
            (sample_dir / "cold.json").write_text(json.dumps({
                "valid": True,
                "screen": "trainee-home",
                "variant": "current-baseline",
                "cache_state": "cold",
                "run_id": "run-1",
                "scenario_images_terminal_ms": 100,
                "hitch_ms_per_s": 0,
                "origin_request_count": 3,
                "image_task_count": 3,
                "image_materialization_total_ms": 10,
            }))

            result = AGGREGATOR.aggregate(
                base,
                expected_per_group=1,
                expected_variants=("current-baseline",),
                expected_screen="trainee-home",
                expected_label_variants={"C": "current-baseline"},
                expected_cohort_id=RESPONSIVENESS_PILOT_COHORT,
                expected_sequence=("C",),
            )

        self.assertFalse(result["complete"])

    def test_aggregator_requires_every_expected_variant(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            for cache_state in ("cold", "same-session-warm"):
                self.write_aggregate_sample(
                    base,
                    "C-01",
                    cache_state=cache_state,
                )

            result = AGGREGATOR.aggregate(
                base,
                expected_per_group=1,
                expected_variants=("current-baseline", "new-candidate"),
                expected_screen="trainee-home",
                expected_label_variants={
                    "C": "current-baseline",
                    "D": "new-candidate",
                },
                expected_cohort_id=RESPONSIVENESS_PILOT_COHORT,
                expected_sequence=("C", "D"),
            )

        self.assertFalse(result["complete"])

    def test_aggregator_rejects_unexpected_variant(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            for variant, label in (
                ("current-baseline", "C"),
                ("unexpected-candidate", "D"),
            ):
                for cache_state in ("cold", "same-session-warm"):
                    self.write_aggregate_sample(
                        base,
                        f"{label}-01",
                        variant=variant,
                        cache_state=cache_state,
                        run_id=(
                            f"{RESPONSIVENESS_PILOT_COHORT}-"
                            f"p{1 if label == 'C' else 2:02d}-{label.lower()}-a01"
                        ),
                    )

            result = AGGREGATOR.aggregate(
                base,
                expected_per_group=1,
                expected_variants=("current-baseline", "new-candidate"),
                expected_screen="trainee-home",
                expected_label_variants={
                    "C": "current-baseline",
                    "D": "new-candidate",
                },
                expected_cohort_id=RESPONSIVENESS_PILOT_COHORT,
                expected_sequence=("C", "D"),
            )

        self.assertFalse(result["complete"])

    def test_aggregator_rejects_duplicate_group_member(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            for index in (1, 2):
                for cache_state in ("cold", "same-session-warm"):
                    self.write_aggregate_sample(
                        base,
                        f"C-{index:02d}",
                        cache_state=cache_state,
                        run_id=f"{RESPONSIVENESS_FORMAL_COHORT}-p01-c-a01",
                    )

            result = AGGREGATOR.aggregate(
                base,
                expected_per_group=2,
                expected_variants=("current-baseline",),
                expected_screen="trainee-home",
                expected_label_variants={"C": "current-baseline"},
                expected_cohort_id=RESPONSIVENESS_FORMAL_COHORT,
                expected_sequence=("C", "C"),
            )

        self.assertFalse(result["complete"])

    def test_aggregator_accepts_exact_variant_and_cache_state_groups(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            for variant, label in (
                ("current-baseline", "C"),
                ("new-candidate", "D"),
            ):
                for cache_state in ("cold", "same-session-warm"):
                    self.write_aggregate_sample(
                        base,
                        f"{label}-01",
                        variant=variant,
                        cache_state=cache_state,
                        run_id=(
                            f"{RESPONSIVENESS_PILOT_COHORT}-"
                            f"p{1 if label == 'C' else 2:02d}-{label.lower()}-a01"
                        ),
                    )

            result = AGGREGATOR.aggregate(
                base,
                expected_per_group=1,
                expected_variants=("current-baseline", "new-candidate"),
                expected_screen="trainee-home",
                expected_label_variants={
                    "C": "current-baseline",
                    "D": "new-candidate",
                },
                expected_cohort_id=RESPONSIVENESS_PILOT_COHORT,
                expected_sequence=("C", "D"),
            )

        self.assertTrue(result["complete"])
        self.assertEqual(result["confirmation_order"], ["AB"])
        self.assertEqual(result["source_identity"], source_identity())
        self.assertTrue(all("run_ids" not in group for group in result["groups"]))

    def test_aggregator_accepts_portfolio_cache_runtime_mapping(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            for position, (variant, label) in enumerate(
                (("cache-bypass", "A"), ("cache-enabled", "B")),
                start=1,
            ):
                for cache_state in ("cold", "same-session-warm"):
                    self.write_aggregate_sample(
                        base,
                        f"{label}-01",
                        variant=variant,
                        cache_state=cache_state,
                        run_id=(
                            f"{RESPONSIVENESS_PILOT_COHORT}-"
                            f"p{position:02d}-{label.lower()}-a01"
                        ),
                    )
                    if cache_state == "same-session-warm":
                        path = base / f"{label}-01" / "warm.json"
                        sample = json.loads(path.read_text())
                        sample.update({
                            "action_to_image_success_terminal_ms": 80,
                            "action_to_view_presented_ms": 90,
                            "origin_response_bytes": 100,
                        })
                        path.write_text(json.dumps(sample))

            result = AGGREGATOR.aggregate(
                base,
                expected_per_group=1,
                expected_variants=("cache-bypass", "cache-enabled"),
                expected_screen="trainee-home",
                expected_label_variants={
                    "A": "cache-bypass",
                    "B": "cache-enabled",
                },
                expected_cohort_id=RESPONSIVENESS_PILOT_COHORT,
                expected_sequence=("A", "B"),
            )

        self.assertTrue(result["complete"], result["identity_errors"])

    def test_aggregator_accepts_null_cold_hitch_without_aggregating_it(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            for position, label in enumerate(("C",), start=1):
                for cache_state in ("cold", "same-session-warm"):
                    self.write_aggregate_sample(
                        base,
                        f"{label}-01",
                        cache_state=cache_state,
                        run_id=(
                            f"{RESPONSIVENESS_PILOT_COHORT}-"
                            f"p{position:02d}-{label.lower()}-a01"
                        ),
                    )
            cold_path = base / "C-01" / "cold.json"
            cold = json.loads(cold_path.read_text())
            cold["hitch_ms_per_s"] = None
            cold_path.write_text(json.dumps(cold))

            result = AGGREGATOR.aggregate(
                base,
                expected_per_group=1,
                expected_variants=("current-baseline",),
                expected_screen="trainee-home",
                expected_label_variants={"C": "current-baseline"},
                expected_cohort_id=RESPONSIVENESS_PILOT_COHORT,
                expected_sequence=("C",),
            )

        self.assertTrue(result["complete"], result["identity_errors"])
        cold_group = next(
            group
            for group in result["groups"]
            if group["cache_state"] == "cold"
        )
        self.assertNotIn("hitch_ms_per_s", cold_group["metrics"])
        self.assertEqual(
            result["source_identity"]["fixtureDatasetSha256"],
            source_identity()["fixtureDatasetSha256"],
        )
        self.assertNotIn("fixtureManifest", result["source_identity"])
        self.assertEqual(
            AGGREGATOR.frozen_execution_sequence(("A", "B"), 10),
            tuple("ABBABAABABBAABABBABA"),
        )
        self.assertEqual(
            AGGREGATOR.frozen_execution_sequence(("A", "B"), 15),
            tuple("ABBABAABABBAABABBABAABBABAABAB"),
        )

    def test_trainer_cache_runtime_aggregate_preserves_domain_request_metrics(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            for position, (variant, label, api_count) in enumerate(
                (
                    ("cache-bypass", "A", 1),
                    ("cache-enabled", "B", 0),
                ),
                start=1,
            ):
                for cache_state in ("cold", "same-session-warm"):
                    self.write_aggregate_sample(
                        base,
                        f"{label}-01",
                        variant=variant,
                        cache_state=cache_state,
                        run_id=(
                            "trainer-home-responsiveness-pilot-20260415-120000-"
                            f"p{position:02d}-{label.lower()}-a01"
                        ),
                        screen="trainer-home",
                    )
                    if cache_state == "same-session-warm":
                        path = base / f"{label}-01" / "warm.json"
                        sample = json.loads(path.read_text())
                        sample.update({
                            "action_to_image_success_terminal_ms": 80,
                            "action_to_view_presented_ms": 90,
                            "trainer_domain_action_to_ready_ms": 70,
                            "trainer_domain_action_to_view_presented_ms": 90,
                            "origin_response_bytes": 600,
                            "trainer_domain_api_origin_request_count": api_count,
                            "trainer_domain_api_response_bytes": 500 * api_count,
                        })
                        path.write_text(json.dumps(sample))

            result = AGGREGATOR.aggregate(
                base,
                expected_per_group=1,
                expected_variants=("cache-bypass", "cache-enabled"),
                expected_screen="trainer-home",
                expected_label_variants={
                    "A": "cache-bypass",
                    "B": "cache-enabled",
                },
                expected_cohort_id=(
                    "trainer-home-responsiveness-pilot-20260415-120000"
                ),
                expected_sequence=("A", "B"),
            )

        self.assertTrue(result["complete"], result["identity_errors"])
        warm_groups = {
            group["variant"]: group
            for group in result["groups"]
            if group["cache_state"] == "same-session-warm"
        }
        self.assertEqual(
            warm_groups["cache-bypass"]["metrics"][
                "trainer_domain_api_origin_request_count"
            ]["p50"],
            1,
        )
        self.assertEqual(
            warm_groups["cache-enabled"]["metrics"][
                "trainer_domain_api_response_bytes"
            ]["p50"],
            0,
        )

    def test_aggregator_rejects_mixed_source_identity(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            for cache_state in ("cold", "same-session-warm"):
                self.write_aggregate_sample(
                    base,
                    "C-01",
                    cache_state=cache_state,
                )
            sample_path = base / "C-01" / "warm.json"
            sample = json.loads(sample_path.read_text())
            sample["source"]["serverBuild"] = "other-server-build"
            sample_path.write_text(json.dumps(sample))

            result = AGGREGATOR.aggregate(
                base,
                expected_per_group=1,
                expected_variants=("current-baseline",),
                expected_screen="trainee-home",
                expected_label_variants={"C": "current-baseline"},
                expected_cohort_id=RESPONSIVENESS_PILOT_COHORT,
                expected_sequence=("C",),
            )

        self.assertFalse(result["complete"])
        self.assertTrue(
            any(
                "source identities do not match" in error
                for error in result["identity_errors"]
            )
        )

    def test_aggregator_rejects_reversed_label_mapping_order(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            for variant, label in (
                ("current-baseline", "C"),
                ("new-candidate", "D"),
            ):
                for cache_state in ("cold", "same-session-warm"):
                    self.write_aggregate_sample(
                        base,
                        f"{label}-01",
                        variant=variant,
                        cache_state=cache_state,
                        run_id=(
                            f"{RESPONSIVENESS_PILOT_COHORT}-"
                            f"p{1 if label == 'C' else 2:02d}-{label.lower()}-a01"
                        ),
                    )

            result = AGGREGATOR.aggregate(
                base,
                expected_per_group=1,
                expected_variants=("current-baseline", "new-candidate"),
                expected_screen="trainee-home",
                expected_label_variants={
                    "D": "new-candidate",
                    "C": "current-baseline",
                },
                expected_cohort_id=RESPONSIVENESS_PILOT_COHORT,
                expected_sequence=("C", "D"),
            )

        self.assertFalse(result["complete"])
        self.assertTrue(
            any(
                "mapping order" in error
                for error in result["identity_errors"]
            )
        )

    def test_aggregator_rejects_every_malformed_required_metric(self):
        missing = object()
        malformed_values = (missing, None, "100", True, float("nan"), float("inf"))
        metrics = (
            "scenario_images_terminal_ms",
            "hitch_ms_per_s",
            "origin_request_count",
            "image_task_count",
            "image_materialization_total_ms",
        )
        for metric in metrics:
            for malformed in malformed_values:
                with (
                    self.subTest(metric=metric, malformed=repr(malformed)),
                    tempfile.TemporaryDirectory() as directory,
                ):
                    base = Path(directory)
                    for cache_state in ("cold", "same-session-warm"):
                        self.write_aggregate_sample(
                            base,
                            "C-01",
                            cache_state=cache_state,
                        )
                    sample_path = base / "C-01" / (
                        "warm.json"
                        if metric == "hitch_ms_per_s" and malformed is None
                        else "cold.json"
                    )
                    sample = json.loads(sample_path.read_text())
                    if malformed is missing:
                        sample.pop(metric)
                    else:
                        sample[metric] = malformed
                    sample_path.write_text(json.dumps(sample))

                    result = AGGREGATOR.aggregate(
                        base,
                        expected_per_group=1,
                        expected_variants=("current-baseline",),
                        expected_screen="trainee-home",
                        expected_label_variants={"C": "current-baseline"},
                        expected_cohort_id=RESPONSIVENESS_PILOT_COHORT,
                        expected_sequence=("C",),
                    )

                self.assertFalse(result["complete"])
                self.assertTrue(
                    any(metric in error for error in result["identity_errors"])
                )

    def test_aggregator_rejects_negative_required_metrics(self):
        metrics = (
            "scenario_images_terminal_ms",
            "hitch_ms_per_s",
            "origin_request_count",
            "image_task_count",
            "image_materialization_total_ms",
        )
        for metric in metrics:
            with self.subTest(metric=metric), tempfile.TemporaryDirectory() as directory:
                base = Path(directory)
                for cache_state in ("cold", "same-session-warm"):
                    self.write_aggregate_sample(
                        base,
                        "C-01",
                        cache_state=cache_state,
                    )
                sample_path = base / "C-01" / "cold.json"
                sample = json.loads(sample_path.read_text())
                sample[metric] = -1
                sample_path.write_text(json.dumps(sample))

                result = AGGREGATOR.aggregate(
                    base,
                    expected_per_group=1,
                    expected_variants=("current-baseline",),
                    expected_screen="trainee-home",
                    expected_label_variants={"C": "current-baseline"},
                    expected_cohort_id=RESPONSIVENESS_PILOT_COHORT,
                    expected_sequence=("C",),
                )

            self.assertFalse(result["complete"])

    def test_aggregator_derives_frozen_formal_confirmation_order(self):
        sequence = tuple("CDDCDCCDCDDC")
        variants = {"C": "current-baseline", "D": "new-candidate"}
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            accepted = {"C": 0, "D": 0}
            for position, label in enumerate(sequence, start=1):
                accepted[label] += 1
                sample_directory = f"{label}-{accepted[label]:02d}"
                run_id = (
                    f"{RESPONSIVENESS_FORMAL_COHORT}-p{position:02d}-"
                    f"{label.lower()}-a01"
                )
                for cache_state in ("cold", "same-session-warm"):
                    self.write_aggregate_sample(
                        base,
                        sample_directory,
                        variant=variants[label],
                        cache_state=cache_state,
                        run_id=run_id,
                    )

            result = AGGREGATOR.aggregate(
                base,
                expected_per_group=6,
                expected_variants=("current-baseline", "new-candidate"),
                expected_screen="trainee-home",
                expected_label_variants=variants,
                expected_cohort_id=RESPONSIVENESS_FORMAL_COHORT,
                expected_sequence=sequence,
            )

        self.assertTrue(result["complete"])
        self.assertEqual(result["confirmation_order"], ["ABBA", "BAAB", "ABBA"])

    def test_aggregator_rejects_mixed_screen_wrong_label_and_missing_run_id(self):
        mutations = (
            {"screen": "trainer-home"},
            {"variant": "new-candidate"},
            {"run_id": ""},
        )
        for mutation in mutations:
            with self.subTest(mutation=mutation), tempfile.TemporaryDirectory() as directory:
                base = Path(directory)
                for cache_state in ("cold", "same-session-warm"):
                    self.write_aggregate_sample(
                        base,
                        "C-01",
                        cache_state=cache_state,
                        **mutation,
                    )

                result = AGGREGATOR.aggregate(
                    base,
                    expected_per_group=1,
                    expected_variants=("current-baseline",),
                    expected_screen="trainee-home",
                    expected_label_variants={"C": "current-baseline"},
                    expected_cohort_id=RESPONSIVENESS_PILOT_COHORT,
                    expected_sequence=("C",),
                )

            self.assertFalse(result["complete"])

    def test_aggregator_rejects_unexpected_label_directory(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            for label in ("C", "D"):
                for cache_state in ("cold", "same-session-warm"):
                    self.write_aggregate_sample(
                        base,
                        f"{label}-01",
                        variant="current-baseline",
                        cache_state=cache_state,
                        run_id=f"run-{label}",
                    )

            result = AGGREGATOR.aggregate(
                base,
                expected_per_group=1,
                expected_variants=("current-baseline",),
                expected_screen="trainee-home",
                expected_label_variants={"C": "current-baseline"},
                expected_cohort_id=RESPONSIVENESS_PILOT_COHORT,
                expected_sequence=("C",),
            )

        self.assertFalse(result["complete"])

    def test_aggregator_rejects_wrong_cohort_swapped_position_label_and_missing_sequence(self):
        mutations = (
            {
                "run_id": (
                    "trainee-home-responsiveness-pilot-20260415-120001-p01-c-a01"
                ),
                "provenance_position": 1,
                "sequence": ("C",),
            },
            {
                "run_id": f"{RESPONSIVENESS_PILOT_COHORT}-p02-c-a01",
                "provenance_position": 2,
                "sequence": ("C",),
            },
            {
                "run_id": f"{RESPONSIVENESS_PILOT_COHORT}-p01-d-a01",
                "provenance_position": 1,
                "sequence": ("C",),
            },
            {
                "run_id": f"{RESPONSIVENESS_PILOT_COHORT}-p01-c-a01",
                "provenance_position": 1,
                "sequence": None,
            },
        )
        for mutation in mutations:
            with self.subTest(mutation=mutation), tempfile.TemporaryDirectory() as directory:
                base = Path(directory)
                for cache_state in ("cold", "same-session-warm"):
                    self.write_aggregate_sample(
                        base,
                        "C-01",
                        cache_state=cache_state,
                        run_id=mutation["run_id"],
                    )
                provenance = base / "C-01" / "provenance-private.json"
                if provenance.is_file():
                    value = json.loads(provenance.read_text())
                    value["sequence_position"] = mutation["provenance_position"]
                    provenance.write_text(json.dumps(value))

                result = AGGREGATOR.aggregate(
                    base,
                    expected_per_group=1,
                    expected_variants=("current-baseline",),
                    expected_screen="trainee-home",
                    expected_label_variants={"C": "current-baseline"},
                    expected_cohort_id=RESPONSIVENESS_PILOT_COHORT,
                    expected_sequence=mutation["sequence"],
                )

            self.assertFalse(result["complete"])

    def test_server_requests_are_partitioned_into_cold_and_warm_waves(self):
        cold_metadata = metadata()
        cold_metadata.update({
            "cacheState": "cold",
            "selectedScenarioOrdinal": 1,
            "expectedScrollIntervals": 0,
        })

        cold = EXTRACTOR.extract(signpost_exports(), cold_metadata, metrics(waves=2))
        warm = EXTRACTOR.extract(signpost_exports(), metadata(), metrics(waves=2))

        self.assertTrue(cold["valid"])
        self.assertTrue(warm["valid"])
        self.assertEqual(cold["origin_request_count"], 3)
        self.assertEqual(warm["origin_request_count"], 3)
        self.assertEqual(cold["origin_request_count_total"], 6)
        self.assertEqual(warm["origin_request_count_total"], 6)

    def test_unrelated_profile_images_do_not_pollute_trainee_card_metrics(self):
        server_metrics = metrics(waves=2)
        server_metrics["requests"].extend([
            {
                "kind": "image",
                "normalizedPath": "/images/trainer-profile.png",
                "resource": "trainer-profile-images",
                "statusCode": 200,
                "aborted": False,
                "startedAt": "2026-04-15T10:00:00.500Z",
            },
            {
                "kind": "image",
                "normalizedPath": "/images/member-profile.png",
                "resource": "member-profile-image",
                "statusCode": 200,
                "aborted": False,
                "startedAt": "2026-04-15T10:00:02.500Z",
            },
        ])
        cold_metadata = metadata()
        cold_metadata.update({
            "cacheState": "cold",
            "selectedScenarioOrdinal": 1,
            "expectedScrollIntervals": 0,
        })

        cold = EXTRACTOR.extract(signpost_exports(), cold_metadata, server_metrics)
        warm = EXTRACTOR.extract(signpost_exports(), metadata(), server_metrics)

        self.assertTrue(cold["valid"])
        self.assertTrue(warm["valid"])
        self.assertEqual(cold["origin_request_count"], 3)
        self.assertEqual(warm["origin_request_count"], 3)
        self.assertEqual(cold["origin_request_count_total"], 6)

    def test_signpost_export_selects_points_of_interest_table(self):
        self.assertEqual(EXTRACTOR.CATEGORY, "PointsOfInterest")
        self.assertIn('[@category="PointsOfInterest"]', EXTRACTOR.export_schema.__code__.co_consts)
        self.assertIn('[@category="PointsOfInterest"]', load("extract_trainer_home_memory_trace.py").XPATH)


if __name__ == "__main__":
    unittest.main()
