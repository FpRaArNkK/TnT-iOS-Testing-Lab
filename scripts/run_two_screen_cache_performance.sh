#!/usr/bin/env bash

set -euo pipefail

usage() {
  cat >&2 <<'USAGE'
Usage: run_two_screen_cache_performance.sh \
  --server-url <url> --expected-server-build <40-char-sha> \
  --device-id <device-selector> --app-path <Profile TnTApp.app> \
  --output-dir <private-dir-outside-repo> \
  [--mode pilot|formal] [--max-attempts 3] \
  [--portfolio-contract] \
  [--public-artifact-dir <repo-dir>] \
  [--release-binary <Release .app executable>] \
  [--regression-receipt <verified JSON receipt>]

Formal mode requires a clean worktree, a fresh public artifact directory,
the inspected Release executable, and a regression receipt.
The app must be a Profile build from repository HEAD with TNTSourceCommit set.
Formal collection verifies all evidence but leaves closeout PENDING.
Run the evaluator with --finalize-closeout only after user review.
USAGE
}

fail() {
  echo "Two-screen cache performance automation failed: $*" >&2
  exit 1
}

server_url=""
expected_server_build=""
device_id=""
app_path=""
output_dir=""
public_artifact_dir=""
release_binary=""
regression_receipt=""
mode="pilot"
max_attempts=3
portfolio_contract=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --server-url) server_url="${2:-}"; shift 2 ;;
    --expected-server-build) expected_server_build="${2:-}"; shift 2 ;;
    --device-id) device_id="${2:-}"; shift 2 ;;
    --app-path) app_path="${2:-}"; shift 2 ;;
    --output-dir) output_dir="${2:-}"; shift 2 ;;
    --public-artifact-dir) public_artifact_dir="${2:-}"; shift 2 ;;
    --release-binary) release_binary="${2:-}"; shift 2 ;;
    --regression-receipt) regression_receipt="${2:-}"; shift 2 ;;
    --mode) mode="${2:-}"; shift 2 ;;
    --max-attempts) max_attempts="${2:-}"; shift 2 ;;
    --portfolio-contract) portfolio_contract=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage; fail "unknown argument: $1" ;;
  esac
done

[[ -n "$server_url" && -n "$expected_server_build" && -n "$device_id" && -n "$app_path" && -n "$output_dir" ]] \
  || { usage; exit 2; }
[[ "$expected_server_build" =~ ^[0-9a-f]{40}$ ]] \
  || fail "expected server build must be a lowercase 40-character SHA"
[[ "$mode" == "pilot" || "$mode" == "formal" ]] || fail "mode must be pilot or formal"
[[ "$max_attempts" =~ ^[1-9][0-9]*$ ]] || fail "max-attempts must be positive"
[[ -d "$app_path" ]] || fail "Profile app not found: $app_path"
if [[ "$mode" == "formal" && $portfolio_contract -eq 0 && ( -z "$public_artifact_dir" || -z "$release_binary" || -z "$regression_receipt" ) ]]; then
  fail "formal mode requires --public-artifact-dir, --release-binary, and --regression-receipt"
fi

for command in curl ditto jq python3 shasum strings xcrun; do
  command -v "$command" >/dev/null || fail "missing command: $command"
done

repo_root="$(cd "$(dirname "$0")/.." && pwd -P)"
path_validator="$repo_root/scripts/validate_private_output_path.py"
output_dir="$(python3 "$path_validator" --repository "$repo_root" --output "$output_dir")" \
  || fail "private output directory must be outside the repository root"
[[ ! -e "$output_dir" ]] || fail "output directory already exists; choose a fresh cohort directory"
if [[ -n "$public_artifact_dir" ]]; then
  public_artifact_dir="$(python3 -c 'import pathlib,sys; print(pathlib.Path(sys.argv[1]).resolve())' "$public_artifact_dir")"
  case "$public_artifact_dir/" in
    "$repo_root"/*) ;;
    *) fail "public artifact directory must stay inside the repository" ;;
  esac
  [[ ! -e "$public_artifact_dir" ]] \
    || fail "public artifact directory already exists; choose a fresh path"
fi

repository_commit="$(git -C "$repo_root" rev-parse HEAD)"
source_status="$(git -C "$repo_root" status --porcelain=v1 --untracked-files=all)"
clean_worktree_verified=true
if [[ -n "$source_status" ]]; then
  clean_worktree_verified=false
fi
if [[ "$mode" == "formal" && "$clean_worktree_verified" != true ]]; then
  fail "formal collection requires a clean tracked and untracked source tree"
fi

app_executable_name="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app_path/Info.plist" 2>/dev/null || true)"
[[ -n "$app_executable_name" ]] || fail "Profile app is missing CFBundleExecutable"
profile_binary="$app_path/$app_executable_name"
[[ -f "$profile_binary" ]] || fail "Profile app executable not found: $profile_binary"
app_commit="$(/usr/libexec/PlistBuddy -c 'Print :TNTSourceCommit' "$app_path/Info.plist" 2>/dev/null || true)"
[[ "$app_commit" =~ ^[0-9a-f]{40}$ ]] \
  || fail "Profile app is missing a valid TNTSourceCommit"
[[ "$app_commit" == "$repository_commit" ]] \
  || fail "Profile app source commit does not match repository HEAD"
strings "$profile_binary" | grep -F -- '-TNTAutomateScreenCachePerformance' >/dev/null \
  || fail "Profile binary does not contain the screen-cache automation marker"
profile_digest="$(shasum -a 256 "$profile_binary" | awk '{print $1}')"

mkdir -p \
  "$output_dir/attempts" \
  "$output_dir/checkpoints" \
  "$output_dir/valid/diet-reentry" \
  "$output_dir/valid/my-page-reentry"
invalid_ledger="$output_dir/invalid-samples.ndjson"
: > "$invalid_ledger"

device_details="$output_dir/device-details-private.json"
xcrun devicectl device info details --device "$device_id" \
  --json-output "$device_details" --quiet >/dev/null \
  || fail "could not resolve the selected physical device"
jq -e '.info.outcome == "success"' "$device_details" >/dev/null \
  || fail "physical-device detail lookup failed"
canonical_device_id="$(jq -er '.result.hardwareProperties.udid | select(type == "string" and length > 0)' "$device_details")" \
  || fail "physical-device details do not contain a canonical UDID"
device_model="$(jq -er '(.result.hardwareProperties.marketingName // .result.hardwareProperties.productType) | select(type == "string" and length > 0)' "$device_details")" \
  || fail "physical-device details do not contain a model"
resolved_os_version="$(jq -er '(.result.deviceProperties.osVersionNumber // .result.deviceProperties.osVersion) | select(type == "string" and length > 0)' "$device_details")" \
  || fail "physical-device details do not contain an OS version"
os_version="iOS ${resolved_os_version#iOS }"

assert_device_unlocked() {
  local destination="$output_dir/device-lock-state-$(date +%s%N)-private.json"
  xcrun devicectl device info lockState --device "$canonical_device_id" \
    --json-output "$destination" --quiet >/dev/null
  jq -e '.info.outcome == "success" and .result.passcodeRequired == false' "$destination" >/dev/null \
    || fail "device is locked; unlock it before collection"
}

server_url="${server_url%/}"
health="$(curl --fail --silent --show-error "$server_url/__health")"
jq -e --arg sha "$expected_server_build" \
  '.ok == true and .buildSha == $sha and .fixtureVersion == "two-surface-image-performance-v1" and .metricsSchemaVersion == 2' \
  <<<"$health" >/dev/null || fail "server identity mismatch"

assert_device_unlocked
xcrun devicectl device install app --device "$canonical_device_id" "$app_path" >/dev/null

extractor="$repo_root/scripts/extract_two_screen_cache_performance_trace.py"
sealer="$repo_root/scripts/seal_two_screen_cache_performance.py"
evaluator="$repo_root/scripts/evaluate_two_screen_cache_performance.py"
checkpoint_evaluator="$repo_root/scripts/evaluate_portfolio_performance_checkpoint.py"
extractor_digest="$(shasum -a 256 "$extractor" | awk '{print $1}')"
cohort="two-screen-cache-${mode}-$(date +%Y%m%d-%H%M%S)"
if [[ "$mode" == "pilot" ]]; then
  sequence=(cache-bypass cache-enabled)
elif [[ $portfolio_contract -eq 1 ]]; then
  sequence=(
    cache-bypass cache-enabled cache-enabled cache-bypass cache-enabled
    cache-bypass cache-bypass cache-enabled cache-bypass cache-enabled
    cache-enabled cache-bypass cache-bypass cache-enabled cache-bypass
    cache-enabled cache-enabled cache-bypass cache-enabled cache-bypass
    cache-bypass cache-enabled cache-enabled cache-bypass cache-enabled
    cache-bypass cache-bypass cache-enabled cache-bypass cache-enabled
  )
else
  sequence=(
    cache-bypass cache-enabled cache-enabled cache-bypass cache-enabled
    cache-bypass cache-bypass cache-enabled cache-bypass cache-enabled
  )
fi

for screen in diet-reentry my-page-reentry; do
  collected_slots=0
  extended_to_maximum=0
  for position_index in "${!sequence[@]}"; do
    position=$((position_index + 1))
    variant="${sequence[$position_index]}"
    accepted=0
    for attempt in $(seq 1 "$max_attempts"); do
      assert_device_unlocked
      run_id="${cohort}-${screen}-p$(printf '%02d' "$position")-a$(printf '%02d' "$attempt")"
      attempt_dir="$output_dir/attempts/$screen/position-$(printf '%02d' "$position")/attempt-$(printf '%02d' "$attempt")"
      mkdir -p "$attempt_dir"
      trace="$attempt_dir/recording.trace"
      metadata="$attempt_dir/metadata.json"
      metrics="$attempt_dir/server-metrics.json"
      sample="$attempt_dir/sample.json"

      create_payload="$(jq -cn \
        --arg run "$run_id" \
        --arg seed "$cohort" \
        '{runId:$run,setActive:false,profile:"realistic-repeat",seed:$seed,memberType:"TRAINEE"}')"
      create="$(curl --fail --silent --show-error \
        -X POST "$server_url/__scenario" \
        -H 'Content-Type: application/json' \
        --data-binary "$create_payload")"
      jq -e --arg run "$run_id" \
        '.ok == true and .scenario.runId == $run and .scenario.memberType == "TRAINEE" and .scenario.manifest.dataset.id == "two-surface-image-performance-v1"' \
        <<<"$create" >/dev/null || fail "scenario creation contract failed"
      manifest_id="$(jq -r '.scenario.manifestId' <<<"$create")"
      fixture_dataset_json="$(jq -cS '.scenario.manifest.dataset' <<<"$create")"
      fixture_dataset_digest="$(printf '%s' "$fixture_dataset_json" | shasum -a 256 | awk '{print $1}')"

      jq -n \
        --arg screen "$screen" \
        --arg variant "$variant" \
        --arg run "$run_id" \
        --arg server_build "$expected_server_build" \
        --arg manifest "$manifest_id" \
        --arg fixture_dataset_digest "sha256:$fixture_dataset_digest" \
        --arg app_commit "$app_commit" \
        --arg profile_digest "sha256:$profile_digest" \
        --arg device_model "$device_model" \
        --arg os_version "$os_version" \
        --argjson portfolio_contract "$portfolio_contract" \
        '{
          screen:$screen,
          variant:$variant,
          runId:$run,
          serverBuild:$server_build,
          fixtureVersion:"two-surface-image-performance-v1",
          fixtureManifest:$manifest
        } + if $portfolio_contract == 1 then {
          source:{
            appCommit:$app_commit,
            serverBuild:$server_build,
            fixtureDatasetSha256:$fixture_dataset_digest,
            profileExecutableDigest:$profile_digest,
            buildConfiguration:"Profile",
            deviceModel:$device_model,
            osVersion:$os_version
          }
        } else {} end' > "$metadata"

      xcrun devicectl device process terminate \
        --device "$canonical_device_id" com.parkminseo.TnTTestingLab >/dev/null 2>&1 || true
      set +e
      xcrun xctrace record \
        --quiet --no-prompt \
        --template TnTImageResponsiveness \
        --device "$canonical_device_id" \
        --time-limit 35s \
        --output "$trace" \
        --env "TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL=$server_url" \
        --env "TNT_PERFORMANCE_MEASUREMENT_RUN_ID=$run_id" \
        --env "TNT_PERFORMANCE_MEASUREMENT_COHORT_ID=$cohort" \
        --env "TNT_PERFORMANCE_MEASUREMENT_FLOW_ID=$screen" \
        --env "TNT_PERFORMANCE_MEASUREMENT_ITERATION_ID=position-$position-attempt-$attempt" \
        --env "TNT_PERFORMANCE_MEASUREMENT_CACHE_NAMESPACE=${run_id}-cache" \
        --env "TNT_SCREEN_CACHE_PERFORMANCE_VARIANT=$variant" \
        --env "TNT_PERFORMANCE_METRICS=1" \
        --launch -- com.parkminseo.TnTTestingLab \
        -TNTScreenCachePerformanceScreen "$screen" \
        -TNTScreenCachePerformanceVariant "$variant" \
        -TNTScreenCachePerformanceDate 2026-04-07 \
        -TNTScreenCachePerformanceDietID 101 \
        -TNTAutomateScreenCachePerformance \
        -TNTPerformanceMetrics \
        >"$attempt_dir/xctrace.log" 2>&1
      trace_rc=$?
      set -e

      curl --fail --silent --show-error \
        "$server_url/__metrics?runId=$run_id" > "$metrics" || true
      extract_rc=1
      if [[ $trace_rc -eq 0 && -s "$metrics" ]]; then
        set +e
        python3 "$extractor" \
          --trace "$trace" \
          --metadata "$metadata" \
          --server-metrics "$metrics" \
          --output "$sample" \
          >"$attempt_dir/extractor.log" 2>&1
        extract_rc=$?
        set -e
      fi
      curl --fail --silent --show-error \
        -X DELETE "$server_url/__scenario?runId=$run_id" >/dev/null 2>&1 || true

      if [[ $trace_rc -eq 0 && $extract_rc -eq 0 ]]; then
        accepted_dir="$output_dir/valid/$screen/$(printf '%02d' "$position")"
        mkdir -p "$accepted_dir"
        cp "$sample" "$accepted_dir/sample.json"
        cp "$metadata" "$accepted_dir/metadata.json"
        cp "$metrics" "$accepted_dir/server-metrics.json"
        trace_archive="$accepted_dir/recording.trace.zip"
        ditto -c -k --keepParent "$trace" "$trace_archive"
        trace_digest="$(shasum -a 256 "$trace_archive" | awk '{print $1}')"
        metadata_digest="$(shasum -a 256 "$metadata" | awk '{print $1}')"
        metrics_digest="$(shasum -a 256 "$metrics" | awk '{print $1}')"
        sample_digest="$(python3 -c \
          'import hashlib,json,sys; value=json.load(open(sys.argv[1], encoding="utf-8")); payload=json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode("utf-8"); print(hashlib.sha256(payload).hexdigest())' \
          "$sample")"
        jq -n \
          --arg trace "$trace_archive" \
          --arg run "$run_id" \
          --arg trace_digest "sha256:$trace_digest" \
          --arg metadata_digest "sha256:$metadata_digest" \
          --arg metrics_digest "sha256:$metrics_digest" \
          --arg sample_digest "sha256:$sample_digest" \
          --arg extractor_digest "sha256:$extractor_digest" \
          --argjson position "$position" \
          --argjson attempt "$attempt" \
          '{
            schemaVersion:1,
            runId:$run,
            sequencePosition:$position,
            attempt:$attempt,
            tracePathLocal:$trace,
            traceDigest:$trace_digest,
            metadataDigest:$metadata_digest,
            serverMetricsDigest:$metrics_digest,
            sampleDigest:$sample_digest,
            extractorDigest:$extractor_digest
          }' \
          > "$accepted_dir/provenance-private.json"
        accepted=1
        echo "accepted screen=$screen position=$position variant=$variant attempt=$attempt"
        break
      fi

      reason="xctrace_exit=$trace_rc extractor_exit=$extract_rc"
      if [[ -s "$sample" ]]; then
        extracted_reason="$(jq -r '.invalidReason // empty' "$sample")"
        if [[ -n "$extracted_reason" ]]; then
          reason="$extracted_reason"
        fi
      fi
      jq -cn \
        --arg screen "$screen" \
        --arg variant "$variant" \
        --arg run "$run_id" \
        --arg reason "$reason" \
        '{screen:$screen,variant:$variant,runId:$run,reason:$reason}' \
        >> "$invalid_ledger"
      echo "retrying invalid sample: screen=$screen position=$position attempt=$attempt reason=$reason" >&2
    done
    [[ $accepted -eq 1 ]] \
      || fail "no valid $screen sample for sequence position $position after $max_attempts attempts"
    collected_slots=$position
    if [[ "$mode" == "formal" && $portfolio_contract -eq 1 ]]; then
      if [[ $position -eq 10 || $position -eq 20 || $position -eq 30 ]]; then
        checkpoint="minimum"
        [[ $position -eq 20 ]] && checkpoint="target"
        [[ $position -eq 30 ]] && checkpoint="maximum"
        sample_args=()
        for sample_path in "$output_dir"/valid/"$screen"/[0-9][0-9]/sample.json; do
          sample_args+=(--sample "$sample_path")
        done
        mkdir -p "$output_dir/checkpoints"
        checkpoint_output="$output_dir/checkpoints/$screen-$checkpoint.json"
        python3 "$checkpoint_evaluator" \
          --scenario "$screen" \
          --checkpoint "$checkpoint" \
          "${sample_args[@]}" \
          --output "$checkpoint_output"
        if [[ $position -eq 20 ]]; then
          if [[ "$(jq -r '.shouldExtend' "$checkpoint_output")" == "false" ]]; then
            break
          fi
          extended_to_maximum=1
        fi
      fi
    fi
  done
  jq -n \
    --arg screen "$screen" \
    --argjson collected_slots "$collected_slots" \
    --argjson extended_to_maximum "$extended_to_maximum" \
    '{
      screen:$screen,
      collectedValidSlots:$collected_slots,
      extendedToMaximum:($extended_to_maximum == 1)
    }' > "$output_dir/checkpoints/$screen-collection.json"
done

jq -s '.' "$invalid_ledger" > "$output_dir/invalid-samples.json"
final_profile_digest="$(shasum -a 256 "$profile_binary" | awk '{print $1}')"
[[ "$final_profile_digest" == "$profile_digest" ]] \
  || fail "Profile executable changed during collection"

if [[ "$mode" == "formal" && $portfolio_contract -eq 0 ]]; then
  evidence_dir="$output_dir/evidence"
  python3 "$sealer" \
    --valid-dir "$output_dir/valid" \
    --invalid-samples "$output_dir/invalid-samples.json" \
    --public-dir "$public_artifact_dir" \
    --evidence-dir "$evidence_dir" \
    --app-commit "$app_commit" \
    --server-build "$expected_server_build" \
    --fixture-manifest "$(jq -r '.fixtureManifest' "$output_dir/valid/diet-reentry/01/metadata.json")" \
    --profile-executable-digest "sha256:$profile_digest" \
    --release-binary "$release_binary" \
    --regression-receipt "$regression_receipt" \
    --device-model "$device_model" \
    --os-version "$os_version" \
    --source-attestation "Physical-device Instruments capture against the frozen local fixture contract"
  python3 "$evaluator" \
    --artifact-dir "$public_artifact_dir" \
    --publication-evidence-dir "$evidence_dir" \
    --raw-evidence-dir "$output_dir/valid" \
    --release-binary "$release_binary" \
    --regression-receipt "$regression_receipt" \
    --expected-app-commit "$app_commit" \
    --allow-pending-closeout
fi

echo "Two-screen cache performance automation completed: mode=$mode portfolio_contract=$portfolio_contract output=$output_dir"
