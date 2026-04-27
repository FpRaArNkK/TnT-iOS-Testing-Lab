#!/usr/bin/env python3

from __future__ import annotations

import subprocess
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path
from unittest.mock import patch

import extract_two_screen_cache_performance_trace as extractor


def signpost_xml(rows: list[dict[str, str | int]]) -> bytes:
    root = ET.Element("trace-query-result")
    node = ET.SubElement(root, "node")
    schema = ET.SubElement(node, "schema", name="os-signpost")
    columns = [
        "time",
        "subsystem",
        "category",
        "name",
        "identifier",
        "event-type",
        "message",
    ]
    for name in columns:
        column = ET.SubElement(schema, "col")
        ET.SubElement(column, "mnemonic").text = name
    for item in rows:
        row = ET.SubElement(node, "row")
        for name in columns:
            value = str(item.get(name, ""))
            child = ET.SubElement(row, name.replace("-", "_"))
            if name == "time":
                child.text = value
            else:
                child.set("fmt", value)
    return ET.tostring(root)


def interval_rows(
    name: str,
    identifier: str,
    start: int,
    end: int,
    screen: str,
    variant: str,
    run_id: str,
) -> list[dict[str, str | int]]:
    message = f"screen={screen} variant={variant} run_id={run_id} thermal=nominal"
    return [
        row(start, name, "begin", message, identifier),
        row(end, name, "end", message, identifier),
    ]


def row(
    timestamp: int,
    name: str,
    event_type: str,
    message: str,
    identifier: str = "",
) -> dict[str, str | int]:
    return {
        "time": timestamp,
        "subsystem": extractor.SUBSYSTEM,
        "category": extractor.CATEGORY,
        "name": name,
        "identifier": identifier,
        "event-type": event_type,
        "message": message,
    }


def semantic_rows(
    scenario: str,
    variant: str,
    run_id: str,
    markers: list[tuple[int, str]],
) -> list[dict[str, str | int]]:
    return [
        row(
            timestamp,
            "PerformanceSemanticMarker",
            "event",
            (
                f"marker={marker} scenario={scenario} "
                f"variant={variant} run_id={run_id}"
            ),
        )
        for timestamp, marker in markers
    ]


def metrics(
    run_id: str,
    manifest: str,
    requests: list[dict],
) -> dict:
    return {
        "runId": run_id,
        "buildSha": "a" * 40,
        "fixtureVersion": "two-surface-image-performance-v1",
        "manifestId": manifest,
        "requests": requests,
    }


def my_page_rows(run_id: str, variant: str) -> list[dict[str, str | int]]:
    repository_outcome = "bypass" if variant == "cache-bypass" else "fresh_hit"
    image_event = (
        "event=image.request.success source=network"
        if variant == "cache-bypass"
        else "event=image.cache.hit source=memory"
    )
    rows = interval_rows(
        "ScreenCacheMyPageReentry",
        "my-page",
        1_000,
        5_000,
        "my-page-reentry",
        variant,
        run_id,
    )
    rows.extend(semantic_rows(
        "my-page-reentry",
        variant,
        run_id,
        [
            (1_100, "action_begin"),
            (2_000, "domain_ready"),
            (3_000, "image_success_terminal"),
            (5_000, "view_presented"),
        ],
    ))
    rows.extend([
        row(
            2_000,
            "RepositoryCacheOutcome",
            "event",
            (
                "repository=UserRepository cache_key=user.my_page_info "
                f"outcome={repository_outcome} run_id={run_id}"
            ),
        ),
        row(
            3_000,
            "RemoteImageCacheOutcome",
            "event",
            f"{image_event} run_id={run_id}",
        ),
        row(
            5_100,
            "ScreenCacheAutomationCompleted",
            "event",
            (
                f"screen=my-page-reentry variant={variant} run_id={run_id} "
                "image_success=true thermal=nominal"
            ),
        ),
    ])
    return rows


class ExtractTwoScreenCachePerformanceTraceTests(unittest.TestCase):
    def test_portfolio_runner_uses_tiered_frozen_sequence(self) -> None:
        runner = Path(__file__).with_name(
            "run_two_screen_cache_performance.sh"
        ).read_text()

        self.assertIn("--portfolio-contract", runner)
        self.assertIn(
            'checkpoint_evaluator="$repo_root/scripts/'
            'evaluate_portfolio_performance_checkpoint.py"',
            runner,
        )
        self.assertIn("$position -eq 10 || $position -eq 20 || $position -eq 30", runner)
        self.assertIn("extended_to_maximum=1", runner)
        self.assertIn("fixtureDatasetSha256:$fixture_dataset_digest", runner)
        self.assertIn("profileExecutableDigest:$profile_digest", runner)

    def test_export_prefers_target_process_signpost_table(self) -> None:
        payload = signpost_xml([
            row(
                1_000,
                "ScreenCacheMyPageReentry",
                "begin",
                "screen=my-page-reentry",
                "my-page",
            ),
        ])
        success = subprocess.CompletedProcess(
            args=["xcrun", "xctrace"],
            returncode=0,
            stdout=payload,
            stderr=b"",
        )

        with patch.object(extractor.subprocess, "run", return_value=success) as run:
            result = extractor.export_signposts(Path("/tmp/fixture.trace"), 1)

        self.assertEqual(result, payload)
        self.assertEqual(run.call_count, 1)
        self.assertIn(
            'table[@schema="os-signpost"][@target-pid="SINGLE"]',
            run.call_args.args[0][-1],
        )

    def test_export_falls_back_to_points_of_interest_table(self) -> None:
        unrelated = signpost_xml([{
            "time": 1_000,
            "subsystem": "com.apple.UIKit",
            "category": extractor.CATEGORY,
            "name": "Unrelated",
            "identifier": "",
            "event-type": "event",
            "message": "",
        }])
        relevant = signpost_xml([
            row(
                2_000,
                "ScreenCacheMyPageReentry",
                "begin",
                "screen=my-page-reentry",
                "my-page",
            ),
        ])
        results = [
            subprocess.CompletedProcess(
                args=["xcrun", "xctrace"],
                returncode=0,
                stdout=unrelated,
                stderr=b"",
            ),
            subprocess.CompletedProcess(
                args=["xcrun", "xctrace"],
                returncode=0,
                stdout=relevant,
                stderr=b"",
            ),
        ]

        with patch.object(extractor.subprocess, "run", side_effect=results) as run:
            result = extractor.export_signposts(Path("/tmp/fixture.trace"), 1)

        self.assertEqual(result, relevant)
        self.assertEqual(run.call_count, 2)
        self.assertIn(
            'table[@schema="os-signpost"][@category="PointsOfInterest"]',
            run.call_args.args[0][-1],
        )

    def test_extracts_valid_diet_bypass_sample(self) -> None:
        run_id = "diet-bypass-01"
        manifest = "sha256:" + "b" * 64
        rows = []
        rows += interval_rows(
            "ScreenCacheDietJourney",
            "journey",
            1_000,
            9_000,
            "diet-reentry",
            "cache-bypass",
            run_id,
        )
        rows += semantic_rows(
            "diet-reentry",
            "cache-bypass",
            run_id,
            [
                (1_200, "action_begin"),
                (3_500, "domain_ready"),
                (8_000, "image_success_terminal"),
                (9_000, "view_presented"),
            ],
        )
        rows += interval_rows(
            "ScreenCacheDietHomeReentry",
            "home",
            1_100,
            4_000,
            "diet-reentry",
            "cache-bypass",
            run_id,
        )
        rows += interval_rows(
            "ScreenCacheDietDetailOpen",
            "detail",
            4_100,
            8_900,
            "diet-reentry",
            "cache-bypass",
            run_id,
        )
        for index, cache_key in enumerate(extractor.SCENARIOS["diet-reentry"]["cacheKeys"]):
            rows.append(row(
                2_000 + index,
                "RepositoryCacheOutcome",
                "event",
                (
                    f"repository=TraineeRepository cache_key={cache_key} "
                    f"outcome=bypass run_id={run_id}"
                ),
            ))
            rows.append(row(
                3_000 + index,
                "RepositoryCacheOutcome",
                "event",
                (
                    f"repository=TraineeRepository cache_key={cache_key} "
                    f"outcome=network_refresh run_id={run_id}"
                ),
            ))
        rows.append(row(
            8_000,
            "RemoteImageCacheOutcome",
            "event",
            f"event=image.request.success source=network run_id={run_id}",
        ))
        rows.append(row(
            9_100,
            "ScreenCacheAutomationCompleted",
            "event",
            (
                f"screen=diet-reentry variant=cache-bypass run_id={run_id} "
                "image_success=true thermal=nominal"
            ),
        ))
        requests = [
            {
                "runId": run_id,
                "phase": "revisit",
                "kind": "api",
                "route": route,
                "responseBytes": 100,
                "finishedAt": (
                    "2026-04-15T17:42:55.000Z"
                    if route == "GET /trainees/diets/:dietId"
                    else "2026-04-15T17:42:54.000Z"
                ),
            }
            for route in extractor.SCENARIOS["diet-reentry"]["apiRoutes"]
        ]
        requests.extend([
            {
                "runId": run_id,
                "phase": "revisit",
                "kind": "image",
                "resource": "trainee-diet-image",
                "responseBytes": 200,
                "startedAt": "2026-04-15T17:42:54.100Z",
            },
            {
                "runId": run_id,
                "phase": "revisit",
                "kind": "image",
                "resource": "trainee-diet-image",
                "responseBytes": 200,
                "startedAt": "2026-04-15T17:42:54.200Z",
            },
            {
                "runId": run_id,
                "phase": "revisit",
                "kind": "core",
                "route": "POST /__scenario/clock/advance",
                "finishedAt": "2026-04-15T17:42:55.000Z",
            },
        ])
        requests.append({
            "runId": run_id,
            "phase": "revisit",
            "kind": "image",
            "resource": "trainee-diet-image",
            "responseBytes": 200,
            "startedAt": "2026-04-15T17:42:55.100Z",
        })
        source = {
            "appCommit": "c" * 40,
            "serverBuild": "a" * 40,
            "fixtureDatasetSha256": "sha256:" + "d" * 64,
            "profileExecutableDigest": "sha256:" + "e" * 64,
            "buildConfiguration": "Profile",
            "deviceModel": "iPhone 13 Pro",
            "osVersion": "iOS 26.5.2",
        }
        result = extractor.extract(
            signpost_xml(rows),
            {
                "screen": "diet-reentry",
                "variant": "cache-bypass",
                "runId": run_id,
                "serverBuild": "a" * 40,
                "fixtureVersion": "two-surface-image-performance-v1",
                "fixtureManifest": manifest,
                "source": source,
            },
            metrics(run_id, manifest, requests),
        )

        self.assertTrue(result["valid"], result["invalidReason"])
        self.assertEqual(result["apiResponseBytes"], 300)
        self.assertEqual(result["imageOriginCount"], 1)
        self.assertEqual(result["repositoryOutcomes"], ["miss", "miss", "miss"])
        self.assertEqual(result["imageSource"], "network")
        self.assertEqual(result["source"], source)

    def test_extracts_valid_my_page_enabled_sample(self) -> None:
        run_id = "my-page-enabled-01"
        manifest = "sha256:" + "c" * 64
        rows = interval_rows(
            "ScreenCacheMyPageReentry",
            "my-page",
            1_000,
            5_000,
            "my-page-reentry",
            "cache-enabled",
            run_id,
        )
        rows.extend(semantic_rows(
            "my-page-reentry",
            "cache-enabled",
            run_id,
            [
                (1_100, "action_begin"),
                (2_000, "domain_ready"),
                (3_000, "image_success_terminal"),
                (5_000, "view_presented"),
            ],
        ))
        rows.extend([
            row(
                2_000,
                "RepositoryCacheOutcome",
                "event",
                (
                    "repository=UserRepository cache_key=user.my_page_info "
                    f"outcome=fresh_hit run_id={run_id}"
                ),
            ),
            row(
                3_000,
                "RemoteImageCacheOutcome",
                "event",
                f"event=image.cache.hit source=memory run_id={run_id}",
            ),
            row(
                5_100,
                "ScreenCacheAutomationCompleted",
                "event",
                (
                    f"screen=my-page-reentry variant=cache-enabled run_id={run_id} "
                    "image_success=true thermal=fair"
                ),
            ),
        ])
        result = extractor.extract(
            signpost_xml(rows),
            {
                "screen": "my-page-reentry",
                "variant": "cache-enabled",
                "runId": run_id,
                "serverBuild": "a" * 40,
                "fixtureVersion": "two-surface-image-performance-v1",
                "fixtureManifest": manifest,
            },
            metrics(run_id, manifest, []),
        )

        self.assertTrue(result["valid"], result["invalidReason"])
        self.assertEqual(result["apiRoutes"], [])
        self.assertEqual(result["imageOriginCount"], 0)
        self.assertEqual(result["repositoryOutcomes"], ["fresh_hit"])
        self.assertEqual(result["imageSource"], "memory")
        self.assertEqual(result["semanticMarkerCounts"], {
            "action_begin": 1,
            "domain_ready": 1,
            "image_success_terminal": 1,
            "view_presented": 1,
        })
        self.assertEqual(result["actionToDomainReadyMs"], 0.001)
        self.assertEqual(result["actionToImageSuccessTerminalMs"], 0.002)
        self.assertEqual(result["actionToViewPresentedMs"], 0.004)

    def test_accepts_real_device_semantic_signpost_name(self) -> None:
        run_id = "my-page-real-device-semantic-name"
        manifest = "sha256:" + "3" * 64
        rows = my_page_rows(run_id, "cache-enabled")
        for item in rows:
            if item["name"] == "PerformanceSemanticMarker":
                item["name"] = "marker=%{public}@"

        result = extractor.extract(
            signpost_xml(rows),
            {
                "screen": "my-page-reentry",
                "variant": "cache-enabled",
                "runId": run_id,
                "serverBuild": "a" * 40,
                "fixtureVersion": "two-surface-image-performance-v1",
                "fixtureManifest": manifest,
            },
            metrics(run_id, manifest, []),
        )

        self.assertTrue(result["valid"], result["invalidReason"])
        self.assertEqual(result["semanticMarkerCounts"], {
            "action_begin": 1,
            "domain_ready": 1,
            "image_success_terminal": 1,
            "view_presented": 1,
        })

    def test_rejects_identity_and_request_contract_mismatch(self) -> None:
        run_id = "my-page-bad-01"
        manifest = "sha256:" + "d" * 64
        rows = interval_rows(
            "ScreenCacheMyPageReentry",
            "my-page",
            1_000,
            5_000,
            "my-page-reentry",
            "cache-enabled",
            run_id,
        )
        rows.extend(semantic_rows(
            "my-page-reentry",
            "cache-enabled",
            run_id,
            [
                (1_100, "action_begin"),
                (2_000, "domain_ready"),
                (3_000, "image_success_terminal"),
                (5_000, "view_presented"),
            ],
        ))
        rows.extend([
            row(
                2_000,
                "RepositoryCacheOutcome",
                "event",
                (
                    "repository=UserRepository cache_key=user.my_page_info "
                    f"outcome=fresh_hit run_id={run_id}"
                ),
            ),
            row(
                3_000,
                "RemoteImageCacheOutcome",
                "event",
                f"event=image.cache.hit source=memory run_id={run_id}",
            ),
            row(
                5_100,
                "ScreenCacheAutomationCompleted",
                "event",
                (
                    f"screen=my-page-reentry variant=cache-enabled run_id={run_id} "
                    "image_success=true thermal=serious"
                ),
            ),
        ])
        server_metrics = metrics(run_id, manifest, [{
            "runId": run_id,
            "phase": "revisit",
            "kind": "api",
            "route": "GET /members",
            "responseBytes": 100,
        }])
        server_metrics["buildSha"] = "e" * 40
        result = extractor.extract(
            signpost_xml(rows),
            {
                "screen": "my-page-reentry",
                "variant": "cache-enabled",
                "runId": run_id,
                "serverBuild": "a" * 40,
                "fixtureVersion": "two-surface-image-performance-v1",
                "fixtureManifest": manifest,
            },
            server_metrics,
        )

        self.assertFalse(result["valid"])
        self.assertIn("API route contract", result["invalidReason"])
        self.assertIn("server identity", result["invalidReason"])
        self.assertIn("thermal state", result["invalidReason"])

    def test_rejects_missing_or_duplicate_semantic_marker(self) -> None:
        run_id = "my-page-semantic-invalid"
        manifest = "sha256:" + "2" * 64
        rows = my_page_rows(run_id, "cache-enabled")
        rows = [
            item
            for item in rows
            if not (
                item["name"] == "PerformanceSemanticMarker"
                and "marker=domain_ready" in str(item["message"])
            )
        ]
        rows.extend(semantic_rows(
            "my-page-reentry",
            "cache-enabled",
            run_id,
            [
                (3_100, "image_success_terminal"),
            ],
        ))

        result = extractor.extract(
            signpost_xml(rows),
            {
                "screen": "my-page-reentry",
                "variant": "cache-enabled",
                "runId": run_id,
                "serverBuild": "a" * 40,
                "fixtureVersion": "two-surface-image-performance-v1",
                "fixtureManifest": manifest,
            },
            metrics(run_id, manifest, []),
        )

        self.assertFalse(result["valid"])
        self.assertIn("semantic marker counts", result["invalidReason"])

    def test_rejects_unexpected_enabled_api_request(self) -> None:
        run_id = "my-page-enabled-unexpected-api"
        manifest = "sha256:" + "e" * 64
        result = extractor.extract(
            signpost_xml(my_page_rows(run_id, "cache-enabled")),
            {
                "screen": "my-page-reentry",
                "variant": "cache-enabled",
                "runId": run_id,
                "serverBuild": "a" * 40,
                "fixtureVersion": "two-surface-image-performance-v1",
                "fixtureManifest": manifest,
            },
            metrics(run_id, manifest, [{
                "runId": run_id,
                "phase": "revisit",
                "kind": "api",
                "route": "GET /notifications",
                "responseBytes": 100,
            }]),
        )

        self.assertFalse(result["valid"])
        self.assertIn("API route contract", result["invalidReason"])
        self.assertEqual(result["apiRoutes"], ["/notifications"])
        self.assertEqual(result["apiResponseBytes"], 100)

    def test_rejects_duplicate_bypass_api_request(self) -> None:
        run_id = "my-page-bypass-duplicate-api"
        manifest = "sha256:" + "f" * 64
        requests = [
            {
                "runId": run_id,
                "phase": "revisit",
                "kind": "api",
                "route": "GET /members",
                "responseBytes": 100,
            },
            {
                "runId": run_id,
                "phase": "revisit",
                "kind": "api",
                "route": "GET /members",
                "responseBytes": 200,
            },
            {
                "runId": run_id,
                "phase": "revisit",
                "kind": "image",
                "resource": "member-profile-image",
                "responseBytes": 300,
            },
        ]
        result = extractor.extract(
            signpost_xml(my_page_rows(run_id, "cache-bypass")),
            {
                "screen": "my-page-reentry",
                "variant": "cache-bypass",
                "runId": run_id,
                "serverBuild": "a" * 40,
                "fixtureVersion": "two-surface-image-performance-v1",
                "fixtureManifest": manifest,
            },
            metrics(run_id, manifest, requests),
        )

        self.assertFalse(result["valid"])
        self.assertIn("API route contract", result["invalidReason"])
        self.assertEqual(result["apiRoutes"], ["/members", "/members"])
        self.assertEqual(result["apiResponseBytes"], 300)

    def test_uses_last_terminal_image_event_after_auxiliary_completion(self) -> None:
        run_id = "my-page-enabled-mixed-image-source"
        manifest = "sha256:" + "1" * 64
        rows = my_page_rows(run_id, "cache-enabled")
        rows.append(row(
            2_500,
            "RemoteImageCacheOutcome",
            "event",
            f"event=image.cache.hit source=disk run_id={run_id}",
        ))
        result = extractor.extract(
            signpost_xml(rows),
            {
                "screen": "my-page-reentry",
                "variant": "cache-enabled",
                "runId": run_id,
                "serverBuild": "a" * 40,
                "fixtureVersion": "two-surface-image-performance-v1",
                "fixtureManifest": manifest,
            },
            metrics(run_id, manifest, []),
        )

        self.assertTrue(result["valid"])
        self.assertIsNone(result["invalidReason"])
        self.assertEqual(result["imageSource"], "memory")

    def test_rejects_when_last_terminal_image_event_has_wrong_source(self) -> None:
        run_id = "my-page-enabled-wrong-terminal-source"
        manifest = "sha256:" + "1" * 64
        rows = my_page_rows(run_id, "cache-enabled")
        rows.append(row(
            3_500,
            "RemoteImageCacheOutcome",
            "event",
            f"event=image.cache.hit source=disk run_id={run_id}",
        ))
        result = extractor.extract(
            signpost_xml(rows),
            {
                "screen": "my-page-reentry",
                "variant": "cache-enabled",
                "runId": run_id,
                "serverBuild": "a" * 40,
                "fixtureVersion": "two-surface-image-performance-v1",
                "fixtureManifest": manifest,
            },
            metrics(run_id, manifest, []),
        )

        self.assertFalse(result["valid"])
        self.assertIn("image source", result["invalidReason"])
        self.assertEqual(result["imageSource"], "unknown")


if __name__ == "__main__":
    unittest.main()
