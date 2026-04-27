#!/usr/bin/env python3

from __future__ import annotations

import argparse
from collections import Counter
import json
import os
import re
import subprocess
import tempfile
import time
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Any


SUBSYSTEM = "com.parkminseo.TnTTestingLab"
CATEGORY = "PointsOfInterest"
SEMANTIC_SIGNPOST_NAMES = {
    "PerformanceSemanticMarker",
    "marker=%{public}@",
}
SCENARIOS = {
    "diet-reentry": {
        "primary": "ScreenCacheDietJourney",
        "spans": {
            "ScreenCacheDietHomeReentry": "diet_home_reentry",
            "ScreenCacheDietDetailOpen": "diet_detail_open",
            "ScreenCacheDietJourney": "diet_journey_active",
        },
        "repository": "TraineeRepository",
        "cacheKeys": [
            "trainee.active_date_list",
            "trainee.active_date_detail",
            "trainee.diet_record_detail",
        ],
        "apiRoutes": [
            "GET /trainees/lessons/calendar",
            "GET /trainees/calendar/:date",
            "GET /trainees/diets/:dietId",
        ],
        "imageResource": "trainee-diet-image",
        "imageAfterBoundaryRoute": "POST /__scenario/clock/advance",
    },
    "my-page-reentry": {
        "primary": "ScreenCacheMyPageReentry",
        "spans": {
            "ScreenCacheMyPageReentry": "my_page_reentry",
        },
        "repository": "UserRepository",
        "cacheKeys": ["user.my_page_info"],
        "apiRoutes": ["GET /members"],
        "imageResource": "member-profile-image",
    },
}
SEMANTIC_MARKERS = (
    "action_begin",
    "domain_ready",
    "image_success_terminal",
    "view_presented",
)


def export_signposts(trace: Path, run_number: int) -> bytes:
    xpaths = [
        (
            f'/trace-toc/run[@number="{run_number}"]/data/'
            'table[@schema="os-signpost"][@target-pid="SINGLE"]'
        ),
        (
            f'/trace-toc/run[@number="{run_number}"]/data/'
            'table[@schema="os-signpost"][@category="PointsOfInterest"]'
        ),
    ]
    errors: list[str] = []
    successful_exports: list[bytes] = []
    for xpath in xpaths:
        command = [
            "xcrun",
            "xctrace",
            "export",
            "--input",
            str(trace),
            "--xpath",
            xpath,
        ]
        for attempt in range(1, 4):
            with tempfile.TemporaryDirectory(prefix=f"tnt-screen-cache-xctrace-{attempt}-") as directory:
                environment = os.environ.copy()
                environment.update({
                    "TMPDIR": directory,
                    "XDG_CACHE_HOME": directory,
                    "XDG_STATE_HOME": directory,
                })
                try:
                    result = subprocess.run(
                        command,
                        cwd=directory,
                        env=environment,
                        capture_output=True,
                        timeout=120,
                    )
                except subprocess.TimeoutExpired:
                    errors.append(f"{xpath}: attempt {attempt} timed out")
                    continue
            if result.returncode == 0 and result.stdout.strip():
                successful_exports.append(result.stdout)
                if relevant_rows(result.stdout):
                    return result.stdout
                break
            errors.append(
                f"{xpath}: "
                + result.stderr.decode("utf-8", errors="replace").strip()
            )
            if attempt < 3:
                time.sleep(2)
    if successful_exports:
        return successful_exports[0]
    raise RuntimeError("xctrace signpost export failed: " + " | ".join(errors))


def parse_nodes(xml_bytes: bytes):
    root = ET.fromstring(xml_bytes)
    registry: dict[str, str] = {}
    for node in root.findall(".//node"):
        schema = node.find("schema")
        if schema is None or schema.get("name") != "os-signpost":
            continue
        columns = [
            column.findtext("mnemonic", default="")
            for column in schema.findall("col")
        ]

        def resolve(element: ET.Element) -> str:
            reference = element.get("ref")
            if reference is not None:
                return registry.get(reference, "")
            value = element.get("fmt")
            if value is None:
                value = (element.text or "").strip()
            element_id = element.get("id")
            if element_id is not None:
                registry[element_id] = value
            for child in element.iter():
                if child is element:
                    continue
                child_reference = child.get("ref")
                child_value = (
                    registry.get(child_reference, "")
                    if child_reference
                    else child.get("fmt")
                )
                if child_value is None:
                    child_value = (child.text or "").strip()
                child_id = child.get("id")
                if child_id is not None:
                    registry[child_id] = child_value
            return value

        for row in node.findall("row"):
            values: dict[str, str] = {}
            raw: dict[str, str] = {}
            for index, child in enumerate(list(row)):
                key = columns[index] if index < len(columns) else child.tag
                values[key] = resolve(child)
                raw[key] = (child.text or "").strip()
            yield values, raw


def ns_value(raw: dict[str, str], key: str = "time") -> int | None:
    value = raw.get(key, "").replace(",", "")
    return int(value) if value.isdigit() else None


def message_field(message: str, key: str) -> str | None:
    match = re.search(rf"(?:^|\s){re.escape(key)}=\s*([^\s]+)", message)
    return match.group(1).replace(",", "") if match else None


def relevant_rows(xml_bytes: bytes) -> list[tuple[dict[str, str], dict[str, str]]]:
    return [
        (values, raw)
        for values, raw in parse_nodes(xml_bytes)
        if values.get("subsystem") == SUBSYSTEM
        and values.get("category", "").lower() == CATEGORY.lower()
    ]


def intervals(
    rows: list[tuple[dict[str, str], dict[str, str]]],
    name: str,
) -> tuple[list[tuple[int, int, str, str]], int, bool]:
    opened: dict[str, tuple[int, str]] = {}
    completed: list[tuple[int, int, str, str]] = []
    begin_count = 0
    invalid = False
    for values, raw in rows:
        if values.get("name") != name:
            continue
        timestamp = ns_value(raw)
        if timestamp is None:
            continue
        identifier = values.get("identifier", "")
        event_type = values.get("event-type", "").lower()
        if event_type == "begin":
            begin_count += 1
            if identifier in opened:
                invalid = True
            opened[identifier] = (timestamp, values.get("message", ""))
        elif event_type == "end":
            start = opened.pop(identifier, None)
            if start is None or timestamp < start[0]:
                invalid = True
                continue
            completed.append((start[0], timestamp, start[1], values.get("message", "")))
    return sorted(completed), begin_count, invalid or bool(opened)


def event_rows(
    rows: list[tuple[dict[str, str], dict[str, str]]],
    name: str,
    start: int,
    end: int,
) -> list[tuple[int, str]]:
    result: list[tuple[int, str]] = []
    for values, raw in rows:
        if (
            values.get("name") != name
            or values.get("event-type", "").lower() != "event"
        ):
            continue
        timestamp = ns_value(raw)
        if timestamp is not None and start <= timestamp <= end:
            result.append((timestamp, values.get("message", "")))
    return sorted(result)


def semantic_event_rows(
    rows: list[tuple[dict[str, str], dict[str, str]]],
    start: int,
    end: int,
) -> list[tuple[int, str]]:
    result: list[tuple[int, str]] = []
    for values, raw in rows:
        if (
            values.get("name") not in SEMANTIC_SIGNPOST_NAMES
            or values.get("event-type", "").lower() != "event"
        ):
            continue
        timestamp = ns_value(raw)
        if timestamp is not None and start <= timestamp <= end:
            result.append((timestamp, values.get("message", "")))
    return sorted(result)


def normalized_route(route: str) -> str:
    return route.removeprefix("GET ")


def extract(
    signpost_xml: bytes,
    metadata: dict[str, Any],
    server_metrics: dict[str, Any],
) -> dict[str, Any]:
    screen = metadata["screen"]
    variant = metadata["variant"]
    run_id = metadata["runId"]
    spec = SCENARIOS[screen]
    rows = relevant_rows(signpost_xml)

    primary_intervals, begin_count, primary_boundary_invalid = intervals(
        rows,
        spec["primary"],
    )
    matching_primary = [
        interval
        for interval in primary_intervals
        if message_field(interval[2], "screen") == screen
        and message_field(interval[2], "variant") == variant
        and message_field(interval[2], "run_id") == run_id
    ]
    primary = matching_primary[0] if len(matching_primary) == 1 else None
    if primary is None:
        start = end = 0
    else:
        start, end = primary[0], primary[1]

    spans: dict[str, float] = {}
    span_intervals: dict[str, tuple[int, int]] = {}
    span_errors: list[str] = []
    for signpost_name, output_name in spec["spans"].items():
        found, _, invalid = intervals(rows, signpost_name)
        selected = [
            interval
            for interval in found
            if start <= interval[0] <= interval[1] <= end
            and message_field(interval[2], "screen") == screen
            and message_field(interval[2], "variant") == variant
            and message_field(interval[2], "run_id") == run_id
        ]
        if len(selected) != 1 or invalid:
            span_errors.append(f"{output_name} interval count/boundary mismatch")
        else:
            spans[output_name] = round((selected[0][1] - selected[0][0]) / 1_000_000, 3)
            span_intervals[output_name] = (selected[0][0], selected[0][1])

    completion_events = event_rows(
        rows,
        "ScreenCacheAutomationCompleted",
        start,
        end + 5_000_000_000,
    )
    matching_completion = [
        event
        for event in completion_events
        if message_field(event[1], "screen") == screen
        and message_field(event[1], "variant") == variant
        and message_field(event[1], "run_id") == run_id
    ]
    completion_timestamp = matching_completion[0][0] if len(matching_completion) == 1 else None
    completion_message = matching_completion[0][1] if len(matching_completion) == 1 else ""

    semantic_events = semantic_event_rows(
        rows,
        start,
        completion_timestamp if completion_timestamp is not None else end,
    )
    semantic_timestamps: dict[str, list[int]] = {
        marker: [] for marker in SEMANTIC_MARKERS
    }
    for timestamp, message in semantic_events:
        marker = message_field(message, "marker")
        if (
            marker in semantic_timestamps
            and message_field(message, "scenario") == screen
            and message_field(message, "variant") == variant
            and message_field(message, "run_id") == run_id
        ):
            semantic_timestamps[marker].append(timestamp)
    semantic_marker_counts = {
        marker: len(timestamps)
        for marker, timestamps in semantic_timestamps.items()
    }
    semantic_marker_counts_valid = all(
        count == 1 for count in semantic_marker_counts.values()
    )
    semantic_marker_order_valid = False
    action_to_domain_ready_ms = None
    action_to_image_success_terminal_ms = None
    action_to_view_presented_ms = None
    if semantic_marker_counts_valid:
        action_timestamp = semantic_timestamps["action_begin"][0]
        domain_timestamp = semantic_timestamps["domain_ready"][0]
        image_timestamp_semantic = semantic_timestamps["image_success_terminal"][0]
        view_timestamp = semantic_timestamps["view_presented"][0]
        semantic_marker_order_valid = (
            action_timestamp <= domain_timestamp <= view_timestamp
            and action_timestamp <= image_timestamp_semantic <= view_timestamp
            and (
                completion_timestamp is None
                or view_timestamp <= completion_timestamp
            )
        )
        action_to_domain_ready_ms = round(
            (domain_timestamp - action_timestamp) / 1_000_000,
            3,
        )
        action_to_image_success_terminal_ms = round(
            (image_timestamp_semantic - action_timestamp) / 1_000_000,
            3,
        )
        action_to_view_presented_ms = round(
            (view_timestamp - action_timestamp) / 1_000_000,
            3,
        )

    repository_events = event_rows(rows, "RepositoryCacheOutcome", start, end)
    expected_outcome = "bypass" if variant == "cache-bypass" else "fresh_hit"
    repository_by_key: dict[str, list[tuple[int, str]]] = {
        key: [] for key in spec["cacheKeys"]
    }
    for timestamp, message in repository_events:
        if (
            message_field(message, "run_id") != run_id
            or message_field(message, "repository") != spec["repository"]
        ):
            continue
        cache_key = message_field(message, "cache_key")
        if cache_key in repository_by_key:
            outcome = message_field(message, "outcome") or "missing"
            if outcome == "network_refresh":
                continue
            repository_by_key[cache_key].append(
                (timestamp, outcome)
            )
    repository_outcomes = [
        "miss" if repository_by_key[key][0][1] == "bypass" else "fresh_hit"
        for key in spec["cacheKeys"]
        if len(repository_by_key[key]) == 1
        and repository_by_key[key][0][1] == expected_outcome
    ]

    image_scope = span_intervals.get("diet_detail_open", (start, end))
    image_events = event_rows(
        rows,
        "RemoteImageCacheOutcome",
        image_scope[0],
        image_scope[1],
    )
    expected_image_event = (
        "image.request.success"
        if variant == "cache-bypass"
        else "image.cache.hit"
    )
    expected_image_source = "network" if variant == "cache-bypass" else "memory"
    terminal_image_events = [
        (timestamp, message)
        for timestamp, message in image_events
        if message_field(message, "run_id") == run_id
        and message_field(message, "event")
        in {"image.request.success", "image.cache.hit"}
    ]
    terminal_image_event = (
        terminal_image_events[-1]
        if terminal_image_events
        else None
    )
    image_timestamp = (
        terminal_image_event[0]
        if terminal_image_event is not None
        and message_field(terminal_image_event[1], "event") == expected_image_event
        and message_field(terminal_image_event[1], "source") == expected_image_source
        else None
    )

    revisit_requests = [
        request
        for request in server_metrics.get("requests", [])
        if request.get("runId") == run_id and request.get("phase") == "revisit"
    ]
    api_requests = [
        request
        for request in revisit_requests
        if request.get("kind") == "api"
    ]
    api_routes = [
        normalized_route(str(request.get("route", "")))
        for request in api_requests
    ]
    all_image_requests = [
        request
        for request in revisit_requests
        if request.get("kind") == "image"
    ]
    image_boundary_route = spec.get("imageAfterBoundaryRoute")
    image_boundary_requests = [
        request
        for request in revisit_requests
        if request.get("kind") == "core"
        and request.get("route") == image_boundary_route
    ]
    if image_boundary_route is not None and image_boundary_requests:
        anchor_finished_at = image_boundary_requests[-1].get("finishedAt", "")
        all_image_requests = [
            request
            for request in all_image_requests
            if request.get("startedAt", "") >= anchor_finished_at
        ]
    image_requests = [
        request
        for request in all_image_requests
        if request.get("resource") == spec["imageResource"]
    ]

    trace_identity_matched = (
        primary is not None
        and len(matching_completion) == 1
        and message_field(primary[3], "screen") == screen
        and message_field(primary[3], "variant") == variant
        and message_field(primary[3], "run_id") == run_id
    )
    server_identity_matched = (
        server_metrics.get("runId") == run_id
        and server_metrics.get("buildSha") == metadata["serverBuild"]
        and server_metrics.get("fixtureVersion") == metadata["fixtureVersion"]
        and server_metrics.get("manifestId") == metadata["fixtureManifest"]
    )
    domain_ready_before_view = (
        semantic_marker_counts_valid
        and semantic_timestamps["domain_ready"][0]
        <= semantic_timestamps["view_presented"][0]
    )
    image_success_before_view = (
        semantic_marker_counts_valid
        and semantic_timestamps["image_success_terminal"][0]
        <= semantic_timestamps["view_presented"][0]
        and message_field(completion_message, "image_success") == "true"
    )
    thermal_state = message_field(completion_message, "thermal") or "unknown"

    invalid_reasons = list(span_errors)
    expected_api_routes = (
        [normalized_route(route) for route in spec["apiRoutes"]]
        if variant == "cache-bypass"
        else []
    )
    expected_image_count = 1 if variant == "cache-bypass" else 0
    checks = {
        "primary interval": primary is not None and not primary_boundary_invalid,
        "single begin marker": begin_count == 1,
        "single view-presented marker": len(matching_completion) == 1,
        "semantic marker counts": semantic_marker_counts_valid,
        "semantic marker ordering": semantic_marker_order_valid,
        "repository outcomes": len(repository_outcomes) == len(spec["cacheKeys"]),
        "image source": image_timestamp is not None,
        "API route contract": Counter(api_routes) == Counter(expected_api_routes),
        "image origin contract": (
            len(all_image_requests) == expected_image_count
            and len(image_requests) == expected_image_count
        ),
        "domain-ready ordering": domain_ready_before_view,
        "image-success ordering": image_success_before_view,
        "trace identity": trace_identity_matched,
        "server identity": server_identity_matched,
        "thermal state": thermal_state in {"nominal", "fair"},
    }
    invalid_reasons.extend(label for label, passed in checks.items() if not passed)

    return {
        "runId": run_id,
        "variant": variant,
        "valid": not invalid_reasons,
        "invalidReason": "; ".join(invalid_reasons) if invalid_reasons else None,
        "spansMs": spans,
        "apiRoutes": api_routes,
        "apiResponseBytes": sum(
            int(request.get("responseBytes", 0))
            for request in api_requests
        ),
        "imageOriginCount": len(image_requests),
        "imageResponseBytes": sum(
            int(request.get("responseBytes", 0))
            for request in image_requests
        ),
        "repositoryOutcomes": repository_outcomes,
        "imageSource": expected_image_source if image_timestamp is not None else "unknown",
        "semanticMarkerCounts": semantic_marker_counts,
        "actionToDomainReadyMs": action_to_domain_ready_ms,
        "actionToImageSuccessTerminalMs": action_to_image_success_terminal_ms,
        "actionToViewPresentedMs": action_to_view_presented_ms,
        "beginMarkerCount": begin_count,
        "viewPresentedMarkerCount": len(matching_completion),
        "domainReadyBeforeViewPresented": domain_ready_before_view,
        "imageSuccessBeforeViewPresented": image_success_before_view,
        "traceIdentityMatched": trace_identity_matched,
        "serverIdentityMatched": server_identity_matched,
        "thermalState": thermal_state,
        "source": metadata.get("source"),
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--trace", type=Path, required=True)
    parser.add_argument("--metadata", type=Path, required=True)
    parser.add_argument("--server-metrics", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--run-number", type=int, default=1)
    args = parser.parse_args()

    metadata = json.loads(args.metadata.read_text(encoding="utf-8"))
    server_metrics = json.loads(args.server_metrics.read_text(encoding="utf-8"))
    result = extract(
        export_signposts(args.trace, args.run_number),
        metadata,
        server_metrics,
    )
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        json.dumps(result, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )
    if not result["valid"]:
        print(f"invalid sample: {result['invalidReason']}", file=os.sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
