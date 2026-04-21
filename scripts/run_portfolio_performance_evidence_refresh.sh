#!/usr/bin/env bash

set -euo pipefail

usage() {
  cat >&2 <<'USAGE'
Usage: run_portfolio_performance_evidence_refresh.sh \
  --server-url <url> --expected-server-build <40-char-sha> \
  --device-id <canonical-device-selector> \
  --app-path <Profile TnTApp.app> \
  --cohort-manifest <final-private-cohort.json> \
  --output-dir <private-dir-outside-repo> \
  [--device-model <expected-model>] [--os-version <expected-version>] \
  [--phase dry-run|responsiveness|memory|all] \
  [--mode pilot|formal] [--max-attempts 3]

dry-run always uses pilot sampling and covers all five responsiveness scenarios.
responsiveness formal mode applies the frozen 5/10/15 checkpoint rule.
memory formal mode collects five 6-reentry series per variant for both image screens.
USAGE
}

fail() {
  echo "Portfolio performance evidence refresh failed: $*" >&2
  exit 1
}

server_url=""
expected_server_build=""
device_id=""
device_model=""
os_version=""
app_path=""
cohort_manifest=""
output_dir=""
phase="dry-run"
mode="pilot"
max_attempts=3

while [[ $# -gt 0 ]]; do
  case "$1" in
    --server-url) server_url="${2:-}"; shift 2 ;;
    --expected-server-build) expected_server_build="${2:-}"; shift 2 ;;
    --device-id) device_id="${2:-}"; shift 2 ;;
    --device-model) device_model="${2:-}"; shift 2 ;;
    --os-version) os_version="${2:-}"; shift 2 ;;
    --app-path) app_path="${2:-}"; shift 2 ;;
    --cohort-manifest) cohort_manifest="${2:-}"; shift 2 ;;
    --output-dir) output_dir="${2:-}"; shift 2 ;;
    --phase) phase="${2:-}"; shift 2 ;;
    --mode) mode="${2:-}"; shift 2 ;;
    --max-attempts) max_attempts="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) usage; fail "unknown argument: $1" ;;
  esac
done

[[ -n "$server_url" && -n "$expected_server_build" && -n "$device_id" && -n "$app_path" && -n "$cohort_manifest" && -n "$output_dir" ]] \
  || { usage; exit 2; }
[[ "$expected_server_build" =~ ^[0-9a-f]{40}$ ]] \
  || fail "expected server build must be a lowercase 40-character SHA"
[[ "$phase" == "dry-run" || "$phase" == "responsiveness" || "$phase" == "memory" || "$phase" == "all" ]] \
  || fail "phase must be dry-run, responsiveness, memory, or all"
[[ "$mode" == "pilot" || "$mode" == "formal" ]] \
  || fail "mode must be pilot or formal"
[[ "$max_attempts" =~ ^[1-9][0-9]*$ ]] \
  || fail "max-attempts must be positive"

repo_root="$(cd "$(dirname "$0")/.." && pwd -P)"
path_validator="$repo_root/scripts/validate_private_output_path.py"
output_dir="$(python3 "$path_validator" --repository "$repo_root" --output "$output_dir")" \
  || fail "private output directory must be outside the repository root"
[[ ! -e "$output_dir" ]] \
  || fail "output directory already exists; choose a fresh orchestration directory"
mkdir -p "$output_dir"

image_runner="$repo_root/scripts/run_image_responsiveness_automation.sh"
screen_runner="$repo_root/scripts/run_two_screen_cache_performance.sh"
memory_runner="$repo_root/scripts/run_trainer_home_memory_automation.sh"
cohort_validator="$repo_root/scripts/validate_portfolio_performance_cohort.py"
device_details="$output_dir/orchestration-device-details-private.json"
xcrun devicectl device info details --device "$device_id" \
  --json-output "$device_details" --quiet >/dev/null \
  || fail "could not resolve the final cohort device"
cohort_validation_receipt="$output_dir/cohort-validation-private.json"
python3 "$cohort_validator" \
  --repository "$repo_root" \
  --manifest "$cohort_manifest" \
  --device-details "$device_details" \
  --profile-app "$app_path" \
  --fixture-server-build "$expected_server_build" \
  --output "$cohort_validation_receipt" \
  || fail "final cohort manifest does not match the measurement inputs"
effective_mode="$mode"
[[ "$phase" == "dry-run" ]] && effective_mode="pilot"

device_args=(
  --device-id "$device_id"
  --xctrace-device "$device_id"
)
[[ -n "$device_model" ]] && device_args+=(--device-model "$device_model")
[[ -n "$os_version" ]] && device_args+=(--os-version "$os_version")
common_args=(
  --server-url "$server_url"
  --expected-server-build "$expected_server_build"
  --app-path "$app_path"
  --mode "$effective_mode"
  --max-attempts "$max_attempts"
)

run_responsiveness() {
  "$image_runner" \
    "${common_args[@]}" \
    "${device_args[@]}" \
    --comparison cache-runtime \
    --screen trainer-home \
    --output-dir "$output_dir/trainer-home-responsiveness"
  "$image_runner" \
    "${common_args[@]}" \
    "${device_args[@]}" \
    --comparison cache-runtime \
    --screen trainee-home \
    --output-dir "$output_dir/trainee-home-responsiveness"
  "$screen_runner" \
    --server-url "$server_url" \
    --expected-server-build "$expected_server_build" \
    --device-id "$device_id" \
    --app-path "$app_path" \
    --mode "$effective_mode" \
    --max-attempts "$max_attempts" \
    --portfolio-contract \
    --output-dir "$output_dir/two-screen-responsiveness"
}

run_memory() {
  local screen
  for screen in trainer-home trainee-home; do
    "$memory_runner" \
      "${common_args[@]}" \
      "${device_args[@]}" \
      --comparison cache-runtime \
      --screen "$screen" \
      --output-dir "$output_dir/$screen-memory"
  done
}

case "$phase" in
  dry-run|responsiveness) run_responsiveness ;;
  memory) run_memory ;;
  all)
    run_responsiveness
    run_memory
    ;;
esac

jq -n \
  --arg phase "$phase" \
  --arg mode "$effective_mode" \
  --arg contract "portfolio-performance-v1" \
  --arg repository_commit "$(git -C "$repo_root" rev-parse HEAD)" \
  --arg cohort_id "$(jq -r '.cohortId' "$cohort_validation_receipt")" \
  --arg cohort_manifest_sha256 "$(jq -r '.cohortManifestSha256' "$cohort_validation_receipt")" \
  '{
    schemaVersion:1,
    contractId:$contract,
    phase:$phase,
    mode:$mode,
    repositoryCommit:$repository_commit,
    cohortId:$cohort_id,
    cohortManifestSha256:$cohort_manifest_sha256,
    completed:true
  }' > "$output_dir/orchestration-private.json"

echo "Portfolio performance evidence refresh completed: phase=$phase mode=$effective_mode output=$output_dir"
