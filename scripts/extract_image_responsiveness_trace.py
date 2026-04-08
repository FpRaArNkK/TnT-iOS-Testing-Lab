#!/usr/bin/env python3

import argparse
import json
import os
import re
import subprocess
import tempfile
import time
import xml.etree.ElementTree as ET
from datetime import datetime
from pathlib import Path


SUBSYSTEM = "com.parkminseo.TnTTestingLab"
CATEGORY = "PointsOfInterest"


def export_schema(trace: Path, run_number: int, schema: str) -> bytes:
    xpath = f'/trace-toc/run[@number="{run_number}"]/data/table[@schema="{schema}"]'
    if schema == "os-signpost":
        xpath += '[@category="PointsOfInterest"]'
    command = [
        "xcrun",
        "xctrace",
        "export",
        "--input",
        str(trace),
        "--xpath",
        xpath,
    ]
    errors = []
    for attempt in range(1, 4):
        with tempfile.TemporaryDirectory(prefix=f"tnt-xctrace-{schema}-{attempt}-") as directory:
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
                errors.append(f"attempt {attempt} timed out after 120 seconds")
                if attempt < 3:
                    time.sleep(2)
                continue
        if result.returncode == 0 and result.stdout.strip():
            return result.stdout
        errors.append(result.stderr.decode("utf-8", errors="replace").strip())
        if attempt < 3:
            time.sleep(2)
    raise RuntimeError(
        f"xctrace export failed for {schema} after 3 attempts: " + " | ".join(errors)
    )


def parse_nodes(xml_bytes: bytes):
    root = ET.fromstring(xml_bytes)
    current_schema = ""
    columns = []
    registry = {}
    for node in root.findall(".//node"):
        schema = node.find("schema")
        if schema is not None:
            current_schema = schema.get("name", "")
            columns = [column.findtext("mnemonic", default="") for column in schema.findall("col")]
        if not current_schema or not columns:
            continue

        def resolve(element):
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

        rows = []
        for row in node.findall("row"):
            values = {}
            raw = {}
            for index, child in enumerate(list(row)):
                key = columns[index] if index < len(columns) else child.tag
                values[key] = resolve(child)
                raw[key] = (child.text or "").strip()
            rows.append((values, raw))
        yield current_schema, rows


def ns_value(raw, key):
    value = raw.get(key, "").replace(",", "")
    return int(value) if value.isdigit() else None


def signpost_interval_analysis(rows, name):
    opened = {}
    result = []
    invalid_boundaries = False
    for values, raw in rows:
        if values.get("subsystem") != SUBSYSTEM or values.get("category") != CATEGORY:
            continue
        if values.get("name") != name:
            continue
        identifier = values.get("identifier")
        timestamp_ns = ns_value(raw, "time")
        if timestamp_ns is None:
            continue
        event_type = values.get("event-type", "").lower()
        if event_type == "begin":
            if identifier in opened:
                invalid_boundaries = True
            opened[identifier] = timestamp_ns
        elif event_type == "end":
            if identifier not in opened:
                invalid_boundaries = True
                continue
            started_at = opened.pop(identifier)
            if timestamp_ns < started_at:
                invalid_boundaries = True
                continue
            result.append((started_at, timestamp_ns, values.get("message", "")))
    return sorted(result), invalid_boundaries or bool(opened)


def signpost_intervals(rows, name):
    return signpost_interval_analysis(rows, name)[0]


def message_field(message: str, key: str):
    match = re.search(rf"(?:^|\s){re.escape(key)}=\s*([^\s]+)", message)
    return match.group(1).replace(",", "") if match else None


def image_request_waves(requests: list[dict], gap_seconds: float = 0.5) -> list[list[dict]]:
    timestamped = []
    for request in requests:
        value = request.get("startedAt")
        if not isinstance(value, str):
            continue
        try:
            timestamped.append((datetime.fromisoformat(value.replace("Z", "+00:00")), request))
        except ValueError:
            continue
    if len(timestamped) != len(requests):
        return [requests] if requests else []

    timestamped.sort(key=lambda item: item[0])
    waves: list[list[dict]] = []
    previous = None
    for started_at, request in timestamped:
        if previous is None or (started_at - previous).total_seconds() > gap_seconds:
            waves.append([])
        waves[-1].append(request)
        previous = started_at
    return waves


def extract(
    exports: dict[str, bytes],
    metadata: dict,
    server_metrics: dict | None = None,
) -> dict:
    screen = metadata["screen"]
    expected_images = 6 if screen == "trainer-home" else 3
    target_image_resource = (
        "trainer-profile-images"
        if screen == "trainer-home"
        else "trainee-diet-image"
    )
    scenario_name = "TrainerImageScenario" if screen == "trainer-home" else "TraineeImageScenario"
    selected_ordinal = int(metadata.get("selectedScenarioOrdinal", 2))
    expected_scenario_intervals = int(metadata.get("expectedScenarioIntervals", 2))
    expected_scroll_intervals = int(metadata.get("expectedScrollIntervals", 2))
    require_automation_completion = bool(metadata.get("requireAutomationCompletion", False))
    require_trace_identity = bool(metadata.get("requireTraceIdentity", False))

    signpost_rows = []
    for schema, rows in parse_nodes(exports["os-signpost"]):
        if schema == "os-signpost":
            signpost_rows.extend(rows)

    scenario_intervals, scenario_boundaries_invalid = signpost_interval_analysis(
        signpost_rows,
        scenario_name,
    )
    scenario = (
        scenario_intervals[selected_ordinal - 1]
        if 0 < selected_ordinal <= len(scenario_intervals)
        else None
    )
    next_scenario_start = (
        scenario_intervals[selected_ordinal][0]
        if selected_ordinal < len(scenario_intervals)
        else None
    )

    def inside_selected_window(timestamp_ns):
        if scenario is None or timestamp_ns is None or timestamp_ns < scenario[0]:
            return False
        return next_scenario_start is None or timestamp_ns < next_scenario_start

    all_scroll_intervals, scroll_boundaries_invalid = signpost_interval_analysis(
        signpost_rows,
        "ImageListScroll",
    )
    scroll_intervals = [
        item for item in all_scroll_intervals if inside_selected_window(item[0])
    ]

    def overlaps_selected_scenario(item):
        return bool(scenario and item[0] < scenario[1] and item[1] > scenario[0])

    all_request_intervals, request_boundaries_invalid = signpost_interval_analysis(
        signpost_rows,
        "ImageRequest",
    )
    request_intervals = [
        item
        for item in all_request_intervals
        if overlaps_selected_scenario(item)
    ]
    all_materialization_intervals, materialization_boundaries_invalid = (
        signpost_interval_analysis(signpost_rows, "ImageDataMaterialization")
    )
    materialization_intervals = [
        item
        for item in all_materialization_intervals
        if overlaps_selected_scenario(item)
    ]
    relevant = [
        (values, raw)
        for values, raw in signpost_rows
        if values.get("subsystem") == SUBSYSTEM and values.get("category") == CATEGORY
    ]

    def occurs_in_selected_scenario(row):
        timestamp_ns = ns_value(row[1], "time")
        return bool(scenario and timestamp_ns is not None and scenario[0] <= timestamp_ns <= scenario[1])

    ready_rows = [
        (values, raw)
        for values, raw in relevant
        if values.get("name") == "ImageReadyForState"
        and values.get("event-type", "").lower() == "event"
        and occurs_in_selected_scenario((values, raw))
    ]
    terminal_rows = [
        (values, raw)
        for values, raw in relevant
        if values.get("name") == "ScenarioImagesTerminal"
        and values.get("event-type", "").lower() == "event"
        and occurs_in_selected_scenario((values, raw))
    ]
    completion_rows = [
        (values, raw)
        for values, raw in relevant
        if values.get("name") == "ImageResponsivenessAutomationCompleted"
        and values.get("event-type", "").lower() == "event"
        and inside_selected_window(ns_value(raw, "time"))
    ]

    terminal_message = terminal_rows[-1][0].get("message", "") if terminal_rows else ""
    ready_success = message_field(terminal_message, "success")
    ready_failure = message_field(terminal_message, "failure")
    terminal_screen = message_field(terminal_message, "screen")
    terminal_variant = message_field(terminal_message, "variant")
    terminal_run_id = message_field(terminal_message, "run_id")
    trace_thermal_states = [
        message_field(values.get("message", ""), "thermal")
        for values, _ in terminal_rows + completion_rows
    ]

    scenario_ms = (scenario[1] - scenario[0]) / 1_000_000 if scenario else None
    scroll_durations_ms = [(end - start) / 1_000_000 for start, end, _ in scroll_intervals]
    scroll_ms = sum(scroll_durations_ms) if scroll_intervals else None

    hitches = []
    for schema, rows in parse_nodes(exports["hitches"]):
        if schema != "hitches":
            continue
        for values, raw in rows:
            start_ns = ns_value(raw, "start")
            duration_ns = ns_value(raw, "duration")
            if (
                start_ns is None
                or duration_ns is None
                or "TnT" not in values.get("process", "")
            ):
                continue
            overlap = sum(
                max(0, min(start_ns + duration_ns, end) - max(start_ns, start))
                for start, end, _ in scroll_intervals
            )
            if overlap > 0:
                hitches.append(overlap)
    hitch_total_ms = sum(hitches) / 1_000_000
    hitch_ms_per_s = hitch_total_ms / (scroll_ms / 1_000) if scroll_ms else None

    thermal_states = []
    for schema, rows in parse_nodes(exports["device-thermal-state-intervals"]):
        if schema == "device-thermal-state-intervals":
            thermal_states.extend(
                values.get("thermal-state", "")
                for values, _ in rows
                if values.get("thermal-state")
            )

    reasons = []
    if scenario is None:
        reasons.append(f"missing scenario interval ordinal {selected_ordinal}")
    if len(scenario_intervals) != expected_scenario_intervals:
        reasons.append(
            f"scenario interval count is {len(scenario_intervals)}, "
            f"expected {expected_scenario_intervals}"
        )
    if scenario_boundaries_invalid:
        reasons.append("scenario intervals contain unmatched or duplicate boundaries")
    if not terminal_rows:
        reasons.append("missing ScenarioImagesTerminal event")
    elif len(terminal_rows) != 1:
        reasons.append(
            f"ScenarioImagesTerminal event count is {len(terminal_rows)}, expected 1"
        )
    if ready_success != str(expected_images):
        reasons.append(f"ready success count is {ready_success}, expected {expected_images}")
    if ready_failure != "0":
        reasons.append(f"ready failure count is {ready_failure}")
    if len(ready_rows) != expected_images:
        reasons.append(
            f"ImageReadyForState event count is {len(ready_rows)}, expected {expected_images}"
        )
    if require_trace_identity and (
        terminal_screen != screen
        or terminal_variant != metadata["variant"]
        or terminal_run_id != metadata["runId"]
    ):
        reasons.append("trace screen, variant, or run identity mismatch")
    if len(scroll_intervals) != expected_scroll_intervals:
        reasons.append(
            f"scroll interval count is {len(scroll_intervals)}, expected {expected_scroll_intervals}"
        )
    if scroll_boundaries_invalid:
        reasons.append("scroll intervals contain unmatched or duplicate boundaries")
    if request_boundaries_invalid:
        reasons.append("image request intervals contain unmatched or duplicate boundaries")
    if materialization_boundaries_invalid:
        reasons.append(
            "image materialization intervals contain unmatched or duplicate boundaries"
        )
    if require_automation_completion and expected_scroll_intervals > 0 and not completion_rows:
        reasons.append("missing responsiveness automation completion event")
    allowed_thermal_states = {"nominal", "fair"}
    if not thermal_states:
        reasons.append("thermal evidence is missing")
    elif any(state.lower() not in allowed_thermal_states for state in thermal_states):
        reasons.append("thermal state is not nominal or fair")
    if any(state not in allowed_thermal_states for state in trace_thermal_states):
        reasons.append("trace thermal state is not nominal or fair")

    image_requests = []
    selected_image_requests = []
    if server_metrics is not None:
        if server_metrics.get("runId") != metadata["runId"]:
            reasons.append("server run identity mismatch")
        requests = server_metrics.get("requests", [])
        if any(
            request.get("aborted") is True
            or int(request.get("statusCode", request.get("status", 0))) >= 400
            for request in requests
        ):
            reasons.append("server request error or abort detected")
        image_requests = [
            request
            for request in requests
            if request.get("kind") == "image"
            and request.get("resource") == target_image_resource
        ]
        image_identity_values = [
            request.get("normalizedPath") or request.get("path")
            for request in image_requests
        ]
        if any(
            not isinstance(identity, str) or not identity.strip()
            for identity in image_identity_values
        ):
            reasons.append("server image identity is missing or blank")
        request_waves = image_request_waves(image_requests)
        if selected_ordinal == 1:
            selected_image_requests = request_waves[0] if request_waves else []
        elif selected_ordinal == 2:
            selected_image_requests = [
                request
                for wave in request_waves[1:]
                for request in wave
            ]
        image_paths = {
            identity
            for identity in image_identity_values
            if isinstance(identity, str) and identity.strip()
        }
        if len(image_paths) != expected_images:
            reasons.append(
                f"server observed {len(image_paths)} unique image identities, expected {expected_images}"
            )

    def duration_total_ms(items):
        return sum(end - start for start, end, _ in items) / 1_000_000

    return {
        "schema_version": 1,
        "valid": not reasons,
        "invalid_reasons": reasons,
        "screen": screen,
        "variant": metadata["variant"],
        "cache_state": metadata["cacheState"],
        "measurement_family": metadata["measurementFamily"],
        "experiment_block_id": metadata["experimentBlockId"],
        "run_id": metadata["runId"],
        "trace_run_number": int(metadata.get("traceRunNumber", 1)),
        "expected_image_count": expected_images,
        "scenario_interval_count": len(scenario_intervals),
        "selected_scenario_ordinal": selected_ordinal,
        "ready_success_count": int(ready_success) if ready_success and ready_success.isdigit() else None,
        "ready_failure_count": int(ready_failure) if ready_failure and ready_failure.isdigit() else None,
        "image_ready_event_count": len(ready_rows),
        "scenario_images_terminal_ms": scenario_ms,
        "scroll_duration_ms": scroll_ms,
        "scroll_interval_count": len(scroll_intervals),
        "scroll_interval_durations_ms": scroll_durations_ms,
        "hitch_count": len(hitches),
        "hitch_total_ms": hitch_total_ms if scroll_intervals else None,
        "hitch_worst_ms": max(hitches) / 1_000_000 if hitches else (0 if scroll_intervals else None),
        "hitch_ms_per_s": hitch_ms_per_s,
        "image_task_count": len(request_intervals),
        "image_materialization_total_ms": duration_total_ms(materialization_intervals),
        "origin_request_count": len(selected_image_requests),
        "origin_request_count_total": len(image_requests),
        "thermal_states": thermal_states,
        "source": metadata["source"],
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--trace", type=Path, required=True)
    parser.add_argument("--metadata", type=Path, required=True)
    parser.add_argument("--server-metrics", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--run-number", type=int, default=1)
    args = parser.parse_args()

    metadata = json.loads(args.metadata.read_text())
    metadata["traceRunNumber"] = args.run_number
    server_metrics = (
        json.loads(args.server_metrics.read_text()) if args.server_metrics else None
    )
    exports = {
        schema: export_schema(args.trace.resolve(), args.run_number, schema)
        for schema in ("os-signpost", "hitches", "device-thermal-state-intervals")
    }
    result = extract(exports, metadata, server_metrics)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({
        "valid": result["valid"],
        "invalid_reasons": result["invalid_reasons"],
        "screen": result["screen"],
        "variant": result["variant"],
        "cache_state": result["cache_state"],
        "scenario_images_terminal_ms": result["scenario_images_terminal_ms"],
        "hitch_ms_per_s": result["hitch_ms_per_s"],
    }, ensure_ascii=False))
    return 0 if result["valid"] else 2


if __name__ == "__main__":
    raise SystemExit(main())
