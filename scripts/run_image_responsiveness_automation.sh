#!/usr/bin/env bash

set -euo pipefail

usage() {
  cat >&2 <<'USAGE'
Prerequisite:
  Build the Profile app from repository HEAD with
    TNT_SOURCE_COMMIT="$(git rev-parse HEAD)"

Usage: run_image_responsiveness_automation.sh \
  --server-url <url> --expected-server-build <sha> \
  --device-id <canonical-device-id> --xctrace-device <same-canonical-device-id> \
  [--device-model <expected-model>] [--os-version <expected-version>] \
  --app-path <Profile TnTApp.app> --output-dir <private-dir> \
  --screen trainer-home|trainee-home \
  [--mode pilot|formal] [--max-attempts 3] \
  [--comparison implementation-history|cache-runtime] \
  [--compare-trainee-candidate]
USAGE
}

fail() { echo "Image responsiveness automation failed: $*" >&2; exit 1; }

server_url=""
expected_server_build=""
device_id=""
xctrace_device=""
device_model=""
os_version=""
app_path=""
output_dir=""
screen=""
mode="pilot"
max_attempts=3
comparison="implementation-history"
compare_trainee_candidate=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --server-url) server_url="${2:-}"; shift 2 ;;
    --expected-server-build) expected_server_build="${2:-}"; shift 2 ;;
    --device-id) device_id="${2:-}"; shift 2 ;;
    --xctrace-device) xctrace_device="${2:-}"; shift 2 ;;
    --device-model) device_model="${2:-}"; shift 2 ;;
    --os-version) os_version="${2:-}"; shift 2 ;;
    --app-path) app_path="${2:-}"; shift 2 ;;
    --output-dir) output_dir="${2:-}"; shift 2 ;;
    --screen) screen="${2:-}"; shift 2 ;;
    --mode) mode="${2:-}"; shift 2 ;;
    --max-attempts) max_attempts="${2:-}"; shift 2 ;;
    --comparison) comparison="${2:-}"; shift 2 ;;
    --compare-trainee-candidate) compare_trainee_candidate=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage; fail "unknown argument: $1" ;;
  esac
done

[[ -n "$server_url" && -n "$expected_server_build" && -n "$device_id" && -n "$xctrace_device" && -n "$app_path" && -n "$output_dir" && -n "$screen" ]] || { usage; exit 2; }
[[ "$device_id" == "$xctrace_device" ]] \
  || fail "device-id and xctrace-device must identify the same canonical device"
command -v python3 >/dev/null || fail "missing command: python3"
repo_root="$(cd "$(dirname "$0")/.." && pwd -P)"
path_validator="$repo_root/scripts/validate_private_output_path.py"
set +e
output_dir="$(python3 "$path_validator" --repository "$repo_root" --output "$output_dir")"
output_rc=$?
set -e
if [[ $output_rc -eq 2 ]]; then
  fail "private output directory must be outside the repository root"
fi
[[ $output_rc -eq 0 ]] || fail "private output directory validation failed"
[[ "$screen" == "trainer-home" || "$screen" == "trainee-home" ]] || fail "screen must be trainer-home or trainee-home"
[[ "$mode" == "pilot" || "$mode" == "formal" ]] || fail "mode must be pilot or formal"
[[ "$comparison" == "implementation-history" || "$comparison" == "cache-runtime" ]] \
  || fail "comparison must be implementation-history or cache-runtime"
if [[ "$comparison" == "cache-runtime" && $compare_trainee_candidate -eq 1 ]]; then
  fail "--compare-trainee-candidate is only valid for implementation-history"
fi
[[ "$max_attempts" =~ ^[1-9][0-9]*$ ]] || fail "max-attempts must be positive"
[[ -d "$app_path" ]] || fail "Profile app not found: $app_path"
[[ ! -e "$output_dir" ]] || fail "output directory already exists; choose a fresh cohort directory"

if [[ "$screen" == "trainer-home" ]]; then
  member_type="TRAINER"
else
  member_type="TRAINEE"
fi

for command in curl jq xcrun shasum strings; do
  command -v "$command" >/dev/null || fail "missing command: $command"
done

extractor="$repo_root/scripts/extract_image_responsiveness_trace.py"
aggregator="$repo_root/scripts/aggregate_image_responsiveness_samples.py"
checkpoint_evaluator="$repo_root/scripts/evaluate_portfolio_performance_checkpoint.py"
server_url="${server_url%/}"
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
  || fail "Profile app is missing a valid TNTSourceCommit; rebuild it from repository HEAD"
[[ "$app_commit" == "$repository_commit" ]] \
  || fail "Profile app source commit does not match repository HEAD"

mkdir -p "$output_dir/attempts" "$output_dir/valid"

requested_device_selector="$device_id"
device_details="$output_dir/device-details-private.json"
xcrun devicectl device info details --device "$requested_device_selector" \
  --json-output "$device_details" --quiet >/dev/null \
  || fail "could not resolve the selected physical device"
jq -e '.info.outcome == "success"' "$device_details" >/dev/null \
  || fail "physical-device detail lookup failed"

canonical_device_id="$(jq -er '
  .result.hardwareProperties.udid
  | select(type == "string" and length > 0)
' "$device_details")" || fail "physical-device details do not contain a canonical UDID"
resolved_device_model="$(jq -er '
  (
    .result.hardwareProperties.marketingName //
    .result.hardwareProperties.productType
  )
  | select(type == "string" and length > 0)
' "$device_details")" || fail "physical-device details do not contain a model"
resolved_os_version="$(jq -er '
  (
    .result.deviceProperties.osVersionNumber //
    .result.deviceProperties.osVersion
  )
  | select(type == "string" and length > 0)
' "$device_details")" || fail "physical-device details do not contain an OS version"

if [[ -n "$device_model" && "$device_model" != "$resolved_device_model" ]]; then
  fail "requested device model does not match the selected physical device"
fi
requested_os_version="${os_version#iOS }"
observed_os_version="${resolved_os_version#iOS }"
if [[ -n "$os_version" && "$requested_os_version" != "$observed_os_version" ]]; then
  fail "requested OS version does not match the selected physical device"
fi
device_id="$canonical_device_id"
xctrace_device="$canonical_device_id"
device_model="$resolved_device_model"
os_version="iOS $observed_os_version"

assert_device_unlocked() {
  local lock_state="$output_dir/device-lock-state-private.json"
  xcrun devicectl device info lockState --device "$device_id" \
    --json-output "$lock_state" --quiet >/dev/null
  jq -e '.info.outcome == "success" and .result.passcodeRequired == false' "$lock_state" >/dev/null \
    || fail "device is locked; unlock it before starting the physical-device cohort"
}

health="$(curl --fail --silent --show-error "$server_url/__health")"
jq -e --arg sha "$expected_server_build" \
  '.ok == true and .buildSha == $sha and .fixtureVersion == "two-surface-image-performance-v1" and .metricsSchemaVersion == 2' \
  <<<"$health" >/dev/null || fail "server identity mismatch"

strings "$profile_binary" | grep -F -- '-TNTAutomateImagePerformanceResponsiveness' >/dev/null \
  || fail "Profile binary does not contain the responsiveness automation marker"
profile_digest="$(shasum -a 256 "$profile_binary" | awk '{print $1}')"
device_identifier_digest="$(printf '%s' "$canonical_device_id" | shasum -a 256 | awk '{print $1}')"

jq -n \
  --arg mode "$mode" \
  --arg screen "$screen" \
  --arg server_build "$expected_server_build" \
  --arg device_id "$device_id" \
  --arg xctrace_device "$xctrace_device" \
  --arg device_model "$device_model" \
  --arg os_version "$os_version" \
  --arg device_identifier_digest "sha256:$device_identifier_digest" \
  --arg app_path "$app_path" \
  --arg app_commit "$app_commit" \
  --arg repository_commit "$repository_commit" \
  --arg profile_digest "sha256:$profile_digest" \
  --argjson clean_worktree_verified "$clean_worktree_verified" \
  '{mode:$mode,screen:$screen,server_build:$server_build,device_id:$device_id,xctrace_device:$xctrace_device,device_model:$device_model,os_version:$os_version,device_identifier_digest:$device_identifier_digest,app_path_local:$app_path,app_commit:$app_commit,repository_commit:$repository_commit,clean_worktree_verified:$clean_worktree_verified,profile_executable_digest:$profile_digest}' \
  > "$output_dir/cohort-private.json"

assert_device_unlocked
xcrun devicectl device install app --device "$device_id" "$app_path" >/dev/null

if [[ "$comparison" == "cache-runtime" ]]; then
  if [[ "$mode" == "pilot" ]]; then
    sequence=(A B)
    required_per_group=1
  else
    sequence=(
      A B B A B A A B A B
      B A A B A B B A B A
      A B B A B A A B A B
    )
    required_per_group=10
  fi
elif [[ "$screen" == "trainer-home" ]]; then
  if [[ "$mode" == "pilot" ]]; then
    sequence=(A B)
    required_per_group=1
  else
    sequence=(A B B A B A A B A B B A)
    required_per_group=6
  fi
else
  if [[ $compare_trainee_candidate -eq 1 && "$mode" == "pilot" ]]; then
    sequence=(C D)
    required_per_group=1
  elif [[ $compare_trainee_candidate -eq 1 ]]; then
    sequence=(C D D C D C C D C D D C)
    required_per_group=6
  elif [[ "$mode" == "pilot" ]]; then
    sequence=(C)
    required_per_group=1
  else
    sequence=(C C C C C)
    required_per_group=5
  fi
fi

accepted_a=0
accepted_b=0
accepted_c=0
accepted_d=0
cohort="${screen}-responsiveness-${mode}-$(date +%Y%m%d-%H%M%S)"
collected_slots=0
extended_to_maximum=0

evaluate_cache_runtime_checkpoint() {
  local checkpoint="$1"
  local sample_args=()
  local sample
  local scenario
  local should_extend=0
  mkdir -p "$output_dir/checkpoints"
  for sample in "$output_dir"/valid/[AB]-*/warm.json; do
    sample_args+=(--sample "$sample")
  done
  if [[ "$screen" == "trainer-home" ]]; then
    for scenario in trainer-home-domain trainer-home-profile-image; do
      python3 "$checkpoint_evaluator" \
        --scenario "$scenario" \
        --checkpoint "$checkpoint" \
        "${sample_args[@]}" \
        --output "$output_dir/checkpoints/$scenario-$checkpoint.json"
      if [[ "$(jq -r '.shouldExtend' "$output_dir/checkpoints/$scenario-$checkpoint.json")" == "true" ]]; then
        should_extend=1
      fi
    done
  else
    scenario="trainee-home-diet-image"
    python3 "$checkpoint_evaluator" \
      --scenario "$scenario" \
      --checkpoint "$checkpoint" \
      "${sample_args[@]}" \
      --output "$output_dir/checkpoints/$scenario-$checkpoint.json"
    if [[ "$(jq -r '.shouldExtend' "$output_dir/checkpoints/$scenario-$checkpoint.json")" == "true" ]]; then
      should_extend=1
    fi
  fi
  return "$should_extend"
}

for position_index in "${!sequence[@]}"; do
  label="${sequence[$position_index]}"
  position=$((position_index + 1))
  if [[ "$comparison" == "cache-runtime" ]]; then
    case "$label" in
      A) variant="cache-bypass" ;;
      B) variant="cache-enabled" ;;
    esac
  else
    case "$label" in
      A) variant="historical-baseline" ;;
      B) variant="existing-candidate" ;;
      C) variant="current-baseline" ;;
      D) variant="new-candidate" ;;
    esac
  fi
  label_lower="$(printf '%s' "$label" | tr '[:upper:]' '[:lower:]')"
  accepted_this_position=0

  for attempt in $(seq 1 "$max_attempts"); do
    assert_device_unlocked
    run_id="${cohort}-p$(printf '%02d' "$position")-${label_lower}-a$(printf '%02d' "$attempt")"
    attempt_dir="$output_dir/attempts/position-$(printf '%02d' "$position")-$label/attempt-$(printf '%02d' "$attempt")"
    mkdir -p "$attempt_dir"
    trace="$attempt_dir/recording.trace"
    metrics="$attempt_dir/server-metrics.json"
    cold_metadata="$attempt_dir/cold-metadata.json"
    warm_metadata="$attempt_dir/warm-metadata.json"
    cold_summary="$attempt_dir/cold.json"
    warm_summary="$attempt_dir/warm.json"

    create_payload="$(jq -cn --arg run "$run_id" --arg seed "$run_id" --arg member_type "$member_type" \
      '{runId:$run,setActive:false,profile:"realistic-repeat",seed:$seed,memberType:$member_type}')"
    create="$(curl --fail --silent --show-error -X POST "$server_url/__scenario" -H 'Content-Type: application/json' --data-binary "$create_payload")"
    jq -e --arg run "$run_id" --arg member_type "$member_type" \
      '.ok == true and .scenario.runId == $run and .scenario.memberType == $member_type and .scenario.manifest.dataset.id == "two-surface-image-performance-v1"' \
      <<<"$create" >/dev/null \
      || fail "scenario creation contract failed"
    manifest_id="$(jq -r '.scenario.manifestId' <<<"$create")"
    fixture_dataset_json="$(jq -cS '.scenario.manifest.dataset' <<<"$create")"
    fixture_dataset_digest="$(printf '%s' "$fixture_dataset_json" | shasum -a 256 | awk '{print $1}')"
    curl --fail --silent --show-error -X POST "$server_url/__metrics/reset" -H 'Content-Type: application/json' \
      --data-binary "$(jq -cn --arg run "$run_id" '{runId:$run}')" >/dev/null

    common_metadata="$(
      jq -cn \
        --arg screen "$screen" \
        --arg variant "$variant" \
        --arg block "$cohort" \
        --arg run "$run_id" \
        --arg app_commit "$app_commit" \
        --arg server_build "$expected_server_build" \
        --arg fixture_manifest "$manifest_id" \
        --arg fixture_dataset_digest "sha256:$fixture_dataset_digest" \
        --arg digest "sha256:$profile_digest" \
        --arg device_model "$device_model" \
        --arg os_version "$os_version" \
        --arg device_identifier_digest "sha256:$device_identifier_digest" \
        '{
          screen:$screen,
          variant:$variant,
          measurementFamily:"responsiveness-network",
          experimentBlockId:$block,
          runId:$run,
          expectedScenarioIntervals:2,
          requireAutomationCompletion:true,
          requireTraceIdentity:true,
          source:{
            appCommit:$app_commit,
            serverBuild:$server_build,
            fixtureManifest:$fixture_manifest,
            fixtureDatasetSha256:$fixture_dataset_digest,
            profileExecutableDigest:$digest,
            buildConfiguration:"Profile",
            deviceModel:$device_model,
            osVersion:$os_version,
            deviceIdentifierDigest:$device_identifier_digest
          }
        }'
    )"
    jq '. + {cacheState:"cold",selectedScenarioOrdinal:1,expectedScrollIntervals:0,requireSemanticMarkers:false}' \
      <<<"$common_metadata" > "$cold_metadata"
    jq '. + {cacheState:"same-session-warm",selectedScenarioOrdinal:2,expectedScrollIntervals:2,requireSemanticMarkers:true}' \
      <<<"$common_metadata" > "$warm_metadata"

    xcrun devicectl device process terminate --device "$device_id" com.parkminseo.TnTTestingLab >/dev/null 2>&1 || true
    set +e
    xcrun xctrace record --quiet --no-prompt --template TnTImageResponsiveness --device "$device_id" --time-limit 35s \
      --output "$trace" \
      --env "TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL=$server_url" \
      --env "TNT_PERFORMANCE_MEASUREMENT_RUN_ID=$run_id" \
      --env "TNT_PERFORMANCE_MEASUREMENT_COHORT_ID=$cohort" \
      --env "TNT_PERFORMANCE_MEASUREMENT_FLOW_ID=$screen" \
      --env "TNT_PERFORMANCE_MEASUREMENT_ITERATION_ID=position-$position-attempt-$attempt" \
      --env "TNT_PERFORMANCE_MEASUREMENT_CACHE_NAMESPACE=${run_id}-cache" \
      --env "TNT_PERFORMANCE_METRICS=1" \
      --env "TNT_IMAGE_PERFORMANCE_VARIANT=$variant" \
      --launch -- com.parkminseo.TnTTestingLab \
      -TNTImagePerformanceScreen "$screen" \
      -TNTImagePerformanceVariant "$variant" \
      -TNTImagePerformanceDate 2026-04-07 \
      -TNTResetImageCaches \
      -TNTAutomateImagePerformanceResponsiveness \
      >"$attempt_dir/xctrace.log" 2>&1
    trace_rc=$?
    set -e

    curl --fail --silent --show-error "$server_url/__metrics?runId=$run_id" > "$metrics" || true
    cold_rc=1
    warm_rc=1
    if [[ $trace_rc -eq 0 && -s "$metrics" ]]; then
      set +e
      python3 "$extractor" --trace "$trace" --metadata "$cold_metadata" --server-metrics "$metrics" \
        --output "$cold_summary" >"$attempt_dir/cold-extractor.log" 2>&1
      cold_rc=$?
      python3 "$extractor" --trace "$trace" --metadata "$warm_metadata" --server-metrics "$metrics" \
        --output "$warm_summary" >"$attempt_dir/warm-extractor.log" 2>&1
      warm_rc=$?
      set -e
    fi
    curl --fail --silent --show-error -X DELETE "$server_url/__scenario?runId=$run_id" >/dev/null 2>&1 || true

    if [[ $trace_rc -eq 0 && $cold_rc -eq 0 && $warm_rc -eq 0 ]]; then
      case "$label" in
        A) accepted_a=$((accepted_a + 1)); accepted_count=$accepted_a ;;
        B) accepted_b=$((accepted_b + 1)); accepted_count=$accepted_b ;;
        C) accepted_c=$((accepted_c + 1)); accepted_count=$accepted_c ;;
        D) accepted_d=$((accepted_d + 1)); accepted_count=$accepted_d ;;
      esac
      valid_dir="$output_dir/valid/$label-$(printf '%02d' "$accepted_count")"
      mkdir -p "$valid_dir"
      cp "$cold_summary" "$valid_dir/cold.json"
      cp "$warm_summary" "$valid_dir/warm.json"
      cp "$metrics" "$valid_dir/server-metrics.json"
      jq -n --arg trace "$trace" --arg position "$position" --arg attempt "$attempt" \
        '{trace_path_local:$trace,sequence_position:($position|tonumber),attempt:($attempt|tonumber)}' > "$valid_dir/provenance-private.json"
      accepted_this_position=1
      echo "accepted position=$position variant=$label attempt=$attempt"
      break
    fi
    echo "retrying position=$position variant=$label after invalid attempt=$attempt" >&2
  done
  [[ $accepted_this_position -eq 1 ]] || fail "no valid sample for sequence position $position after $max_attempts attempts"
  collected_slots=$position
  if [[ "$comparison" == "cache-runtime" && "$mode" == "formal" ]]; then
    if [[ $position -eq 10 ]]; then
      evaluate_cache_runtime_checkpoint minimum || true
    elif [[ $position -eq 20 ]]; then
      if evaluate_cache_runtime_checkpoint target; then
        break
      fi
      extended_to_maximum=1
      required_per_group=15
    elif [[ $position -eq 30 ]]; then
      evaluate_cache_runtime_checkpoint maximum || true
    fi
  fi
done

if [[ "$comparison" == "cache-runtime" ]]; then
  [[ $accepted_a -eq $required_per_group && $accepted_b -eq $required_per_group ]] \
    || fail "valid cache-runtime sample target not reached"
elif [[ "$screen" == "trainer-home" ]]; then
  [[ $accepted_a -eq $required_per_group && $accepted_b -eq $required_per_group ]] \
    || fail "valid Trainer sample target not reached"
else
  if [[ $compare_trainee_candidate -eq 1 ]]; then
    [[ $accepted_c -eq $required_per_group && $accepted_d -eq $required_per_group ]] \
      || fail "valid Trainee comparison sample target not reached"
  else
    [[ $accepted_c -eq $required_per_group ]] || fail "valid Trainee sample target not reached"
  fi
fi

final_profile_digest="$(shasum -a 256 "$profile_binary" | awk '{print $1}')"
[[ "$final_profile_digest" == "$profile_digest" ]] || fail "Profile executable changed during collection"
aggregator_variant_args=()
aggregator_label_args=()
if [[ "$comparison" == "cache-runtime" ]]; then
  aggregator_variant_args=(
    --expected-variant "cache-bypass"
    --expected-variant "cache-enabled"
  )
  aggregator_label_args=(
    --expected-label-variant "A=cache-bypass"
    --expected-label-variant "B=cache-enabled"
  )
elif [[ "$screen" == "trainer-home" ]]; then
  aggregator_variant_args=(
    --expected-variant "historical-baseline"
    --expected-variant "existing-candidate"
  )
  aggregator_label_args=(
    --expected-label-variant "A=historical-baseline"
    --expected-label-variant "B=existing-candidate"
  )
elif [[ $compare_trainee_candidate -eq 1 ]]; then
  aggregator_variant_args=(
    --expected-variant "current-baseline"
    --expected-variant "new-candidate"
  )
  aggregator_label_args=(
    --expected-label-variant "C=current-baseline"
    --expected-label-variant "D=new-candidate"
  )
else
  aggregator_variant_args=(--expected-variant "current-baseline")
  aggregator_label_args=(--expected-label-variant "C=current-baseline")
fi
aggregator_sequence_args=()
for label in "${sequence[@]:0:$collected_slots}"; do
  aggregator_sequence_args+=(--expected-sequence-label "$label")
done
python3 "$aggregator" --base-dir "$output_dir/valid" --expected-per-group "$required_per_group" \
  --expected-screen "$screen" \
  --expected-cohort-id "$cohort" \
  "${aggregator_variant_args[@]}" \
  "${aggregator_label_args[@]}" \
  "${aggregator_sequence_args[@]}" \
  --output "$output_dir/aggregate.json"
echo "Image responsiveness automation completed: screen=$screen mode=$mode slots=$collected_slots extended=$extended_to_maximum"
