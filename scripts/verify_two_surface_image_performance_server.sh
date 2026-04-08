#!/usr/bin/env bash

set -euo pipefail

usage() {
  cat >&2 <<'USAGE'
Usage: verify_two_surface_image_performance_server.sh \
  --server-url <url> \
  --expected-build-sha <40-character-sha>
USAGE
}

fail() {
  echo "Two-surface server verification failed: $*" >&2
  exit 1
}

server_url=""
expected_build_sha=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --server-url) server_url="${2:-}"; shift 2 ;;
    --expected-build-sha) expected_build_sha="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
  esac
done

[[ -n "$server_url" && -n "$expected_build_sha" ]] || { usage; exit 2; }
[[ "$expected_build_sha" =~ ^[0-9a-f]{40}$ ]] || fail "expected build SHA must be a lowercase 40-character Git SHA"
for command in curl jq; do
  command -v "$command" >/dev/null || fail "missing command: $command"
done

server_url="${server_url%/}"
run_id="two-surface-readiness-$(date +%s)-$$"

cleanup() {
  curl --fail --silent --show-error \
    -X DELETE "$server_url/__scenario?runId=$run_id" >/dev/null 2>&1 || true
}
trap cleanup EXIT

health_json="$(curl --fail --silent --show-error "$server_url/__health")"
jq -e \
  --arg build_sha "$expected_build_sha" \
  '.ok == true and
   .service == "tnt-caching-fixture-server" and
   .buildSha == $build_sha and
   .fixtureVersion == "two-surface-image-performance-v1" and
   .metricsSchemaVersion == 2' \
  <<<"$health_json" >/dev/null || fail "deployed server identity does not match the measurement contract"

create_json="$(
  jq -cn --arg run_id "$run_id" '{
    runId: $run_id,
    setActive: false,
    profile: "realistic-repeat",
    seed: "two-surface-readiness"
  }' |
    curl --fail --silent --show-error \
      -X POST "$server_url/__scenario" \
      -H 'Content-Type: application/json' \
      --data-binary @-
)"

jq -e \
  --arg run_id "$run_id" \
  '.ok == true and
   .scenario.runId == $run_id and
   .scenario.profile == "realistic-repeat" and
   .scenario.manifest.schemaVersion == 1 and
   .scenario.manifest.imagePayloadSet == "realistic-image-payloads-v1" and
   .scenario.manifest.dataset.id == "two-surface-image-performance-v1" and
   .scenario.manifest.dataset.measurementDate == "2026-04-07" and
   (.scenario.manifest.dataset.trainees | length) == 6 and
   (.scenario.manifest.dataset.screens.trainerHome.lessonIds | length) == 6 and
   (.scenario.manifest.dataset.screens.trainerHome.profileImageNames | length) == 6 and
   (.scenario.manifest.dataset.screens.trainerHome.profileImageNames | unique | length) == 6 and
   .scenario.manifest.dataset.screens.traineeHome.traineeId == 1 and
   (.scenario.manifest.dataset.screens.traineeHome.dietIds | length) == 3 and
   (.scenario.manifest.dataset.screens.traineeHome.dietImageNames | length) == 3 and
   (.scenario.manifest.dataset.screens.traineeHome.dietImageNames | unique | length) == 3' \
  <<<"$create_json" >/dev/null || fail "deployed fixture manifest does not provide the frozen 6-image/3-image dataset"

trainer_json="$(curl --fail --silent --show-error \
  -H "X-C4-Run-Id: $run_id" \
  "$server_url/trainers/lessons/2026-04-07")"
jq -e \
  '.count == 6 and
   (.lessons | length) == 6 and
   ([.lessons[].traineeProfileImageUrl] | unique | length) == 6' \
  <<<"$trainer_json" >/dev/null || fail "Trainer Home response is not the required six-image surface"

trainee_json="$(curl --fail --silent --show-error \
  -H "X-C4-Run-Id: $run_id" \
  "$server_url/trainees/calendar/2026-04-07")"
jq -e \
  '(.diets | length) == 3 and
   ([.diets[].dietImageUrl] | unique | length) == 3' \
  <<<"$trainee_json" >/dev/null || fail "Trainee Home response is not the required three-image surface"

manifest_id="$(jq -r '.scenario.manifestId' <<<"$create_json")"
echo "Two-surface server verification passed"
echo "buildSha=$expected_build_sha"
echo "fixtureVersion=two-surface-image-performance-v1"
echo "manifestId=$manifest_id"
