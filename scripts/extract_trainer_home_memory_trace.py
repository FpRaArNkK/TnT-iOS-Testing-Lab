#!/usr/bin/env python3

import argparse
import json
import os
import re
import subprocess
import tempfile
import time
import xml.etree.ElementTree as ET
from pathlib import Path


XPATH = (
    '/trace-toc/run[@number="1"]/data/'
    'table[@schema="os-signpost"][@category="PointsOfInterest"]'
)
FIELD = re.compile(r"([a-z_]+)=\s*([^\s]+)")


def _resolved(element, by_id):
    if element is None:
        return ""
    reference = element.get("ref")
    target = by_id.get(reference, element) if reference else element
    return target.get("fmt") or (target.text or "")


def export_signposts(trace: Path) -> bytes:
    command = ["xcrun", "xctrace", "export", "--input", str(trace), "--xpath", XPATH]
    errors = []
    for attempt in range(1, 4):
        with tempfile.TemporaryDirectory(prefix=f"tnt-xctrace-export-{attempt}-") as directory:
            environment = os.environ.copy()
            environment.update({"TMPDIR": directory, "XDG_CACHE_HOME": directory, "XDG_STATE_HOME": directory})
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
    raise RuntimeError("xctrace export failed after 3 attempts: " + " | ".join(errors))


def _fields(metadata: str) -> dict[str, str]:
    return {key: value.replace(",", "") for key, value in FIELD.findall(metadata)}


def _slope(values: list[int]) -> float:
    if len(values) < 2:
        return 0.0
    x_mean = (len(values) - 1) / 2
    y_mean = sum(values) / len(values)
    denominator = sum((index - x_mean) ** 2 for index in range(len(values)))
    return sum((index - x_mean) * (value - y_mean) for index, value in enumerate(values)) / denominator


def parse_signposts(xml_bytes: bytes) -> list[dict]:
    root = ET.fromstring(xml_bytes)
    by_id = {item.get("id"): item for item in root.iter() if item.get("id")}
    rows = []
    for row in root.iter("row"):
        name = _resolved(row.find("signpost-name"), by_id)
        if not name:
            continue
        metadata = _resolved(row.find(".//os-log-metadata"), by_id)
        timestamp = _resolved(row.find("event-time"), by_id).replace(",", "")
        rows.append({
            "name": name,
            "event_type": _resolved(row.find("event-type"), by_id),
            "timestamp_ns": int(timestamp) if timestamp.isdigit() else 0,
            "fields": _fields(metadata),
        })
    return sorted(rows, key=lambda item: item["timestamp_ns"])


def extract(
    xml_bytes: bytes,
    screen: str,
    variant: str,
    run_id: str,
    server_metrics: dict | None = None,
    source: dict | None = None,
) -> dict:
    rows = parse_signposts(xml_bytes)
    reasons = []
    expected_image_count = {"trainer-home": 6, "trainee-home": 3}.get(screen)
    interval_name = {
        "trainer-home": "TrainerImageScenario",
        "trainee-home": "TraineeImageScenario",
    }.get(screen)
    target_image_resource = {
        "trainer-home": "trainer-profile-images",
        "trainee-home": "trainee-diet-image",
    }.get(screen)
    if expected_image_count is None or interval_name is None:
        raise ValueError(f"unsupported screen: {screen}")

    def named(name):
        return [row for row in rows if row["name"] == name]

    def sample(row):
        fields = row["fields"]
        return {
            "timestamp_ns": row["timestamp_ns"],
            "screen": fields.get("screen"),
            "variant": fields.get("variant"),
            "run_id": fields.get("run_id"),
            "thermal": fields.get("thermal"),
            "index": int(fields.get("index", "-1")),
            "physical_footprint_bytes": int(fields.get("footprint_bytes", "0")),
            "peak_physical_footprint_bytes": int(fields.get("peak_bytes", "0")),
        }

    terminal_samples = [sample(row) for row in named("ImageMemorySample")]
    idle_samples = [sample(row) for row in named("ImageMemoryIdleSample")]
    terminals = named("ScenarioImagesTerminal")
    ready = named("ImageReadyForState")
    completed = named("ImageMemorySeriesCompleted")
    intervals = named(interval_name)
    expected_indexes = list(range(7))

    if [item["index"] for item in terminal_samples] != expected_indexes:
        reasons.append("terminal indexes must be 0...6")
    if [item["index"] for item in idle_samples] != expected_indexes:
        reasons.append("idle indexes must be 0...6")

    identity_rows = terminal_samples + idle_samples
    if any(item["screen"] != screen or item["variant"] != variant or item["run_id"] != run_id for item in identity_rows):
        reasons.append("trace screen, variant, or run identity mismatch")
    event_identity_rows = terminals + completed
    if any(
        row["fields"].get("screen") != screen
        or row["fields"].get("variant") != variant
        or row["fields"].get("run_id") != run_id
        for row in event_identity_rows
    ):
        reasons.append("trace event identity mismatch")
    if any(item["thermal"] not in {"nominal", "fair"} for item in identity_rows) or any(
        row["fields"].get("thermal") not in {"nominal", "fair"} for row in event_identity_rows
    ):
        reasons.append("thermal state is not nominal or fair")

    if len(terminals) != 7 or any(
        row["fields"].get("screen") != screen
        or row["fields"].get("variant") != variant
        or row["fields"].get("run_id") != run_id
        or row["fields"].get("success") != str(expected_image_count)
        or row["fields"].get("failure") != "0"
        for row in terminals
    ):
        reasons.append(
            f"seven successful {expected_image_count}/{expected_image_count} scenario terminals are required"
        )
    expected_ready_count = expected_image_count * 7
    if len(ready) != expected_ready_count or any(row["fields"].get("success") != "1" for row in ready):
        reasons.append(f"{expected_ready_count} successful image terminal events are required")
    begin_count = sum(row["event_type"].lower() == "begin" for row in intervals)
    end_count = sum(row["event_type"].lower() == "end" for row in intervals)
    if begin_count != 7 or end_count != 7:
        reasons.append(f"seven closed {interval_name} intervals are required")
    interval_open = False
    interval_boundaries_invalid = False
    for row in intervals:
        event_type = row["event_type"].lower()
        if event_type == "begin":
            if interval_open:
                interval_boundaries_invalid = True
            interval_open = True
        elif event_type == "end":
            if not interval_open:
                interval_boundaries_invalid = True
            interval_open = False
    if interval_open or interval_boundaries_invalid:
        reasons.append("scenario interval boundaries are misordered or unclosed")
    if len(completed) != 1 or completed[0]["fields"].get("sample_count") != "7":
        reasons.append("one seven-sample completion event is required")

    if server_metrics is not None:
        if server_metrics.get("runId") != run_id:
            reasons.append("server run identity mismatch")
        requests = server_metrics.get("requests", [])
        if any(request.get("aborted") is True or int(request.get("statusCode", request.get("status", 0))) >= 400 for request in requests):
            reasons.append("server request error or abort detected")
        target_requests = [
            request
            for request in requests
            if request.get("kind") == "image"
            and request.get("resource") == target_image_resource
        ]
        image_identity_values = [
            request.get("normalizedPath") or request.get("path")
            for request in target_requests
        ]
        if any(
            not isinstance(identity, str) or not identity.strip()
            for identity in image_identity_values
        ):
            reasons.append("server image identity is missing or blank")
        image_paths = {
            identity
            for identity in image_identity_values
            if isinstance(identity, str) and identity.strip()
        }
        if len(image_paths) != expected_image_count:
            reasons.append(f"server did not observe all {expected_image_count} image identities")

    terminal_values = [item["physical_footprint_bytes"] for item in terminal_samples]
    idle_values = [item["physical_footprint_bytes"] for item in idle_samples]
    all_samples = terminal_samples + idle_samples
    result = {
        "schema_version": 1,
        "valid": not reasons,
        "invalid_reasons": reasons,
        "screen": screen,
        "variant": variant,
        "run_id": run_id,
        "terminal_sample_count": len(terminal_samples),
        "idle_sample_count": len(idle_samples),
        "scenario_terminal_count": len(terminals),
        "image_ready_success_count": sum(row["fields"].get("success") == "1" for row in ready),
        "scenario_interval_begin_count": begin_count,
        "scenario_interval_end_count": end_count,
        "terminal_samples": terminal_samples,
        "idle_samples": idle_samples,
        "terminal_growth_bytes": terminal_values[-1] - terminal_values[0] if len(terminal_values) == 7 else None,
        "idle_growth_bytes": idle_values[-1] - idle_values[0] if len(idle_values) == 7 else None,
        "terminal_ols_slope_bytes_per_reentry": _slope(terminal_values),
        "idle_ols_slope_bytes_per_reentry": _slope(idle_values),
        "terminal_peak_bytes": max(terminal_values, default=None),
        "idle_peak_bytes": max(idle_values, default=None),
        "peak_physical_footprint_bytes": max(
            (item["peak_physical_footprint_bytes"] for item in all_samples), default=None
        ),
    }
    if source is not None:
        result["source"] = source
    return result


def main() -> int:
    parser = argparse.ArgumentParser()
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--trace", type=Path)
    source.add_argument("--xml", type=Path)
    parser.add_argument("--screen", default="trainer-home")
    parser.add_argument("--variant", required=True)
    parser.add_argument("--run-id", required=True)
    parser.add_argument("--server-metrics", type=Path)
    parser.add_argument("--source-metadata", type=Path, required=True)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    xml_bytes = args.xml.read_bytes() if args.xml else export_signposts(args.trace)
    metrics = json.loads(args.server_metrics.read_text()) if args.server_metrics else None
    source_metadata = json.loads(args.source_metadata.read_text())
    result = extract(
        xml_bytes,
        args.screen,
        args.variant,
        args.run_id,
        metrics,
        source_metadata,
    )
    serialized = json.dumps(result, ensure_ascii=False, indent=2) + "\n"
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(serialized)
    print(serialized, end="")
    return 0 if result["valid"] else 2


if __name__ == "__main__":
    raise SystemExit(main())
