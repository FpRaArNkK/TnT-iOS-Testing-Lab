#!/usr/bin/env bash

set -euo pipefail

usage() {
  cat >&2 <<'EOF'
Simulator readiness:
  run_real_device_performance_measurement.sh \
    --mode simulator-readiness \
    --server-url <url> \
    --expected-build-sha <sha> \
    --simulator-udid <udid> \
    --output <path> [--run-id <id>]

Physical screening iteration:
  run_real_device_performance_measurement.sh \
    --mode physical-screening \
    --server-url <url> \
    --expected-build-sha <sha> \
    --device-udid <udid> \
    --app-path <path-to-app> \
    --flow-id <id> \
    --screen-id <screen-marker-id> \
    --primary-route <server-route> \
    --cohort-id <id> \
    --iteration-id <id> \
    --seed <seed> \
    --output <path> [--raw-dir <path>] [--run-id <id>] [--timeout-seconds <seconds>] [--settle-seconds <seconds>] \
    [--cache-namespace <id>] [--request-expectation <observed|cache-hit>] [--cache-key <key>]

Physical sealed cohort:
  Prerequisite: build the Release app from a clean worktree with the xcodebuild argument
    TNT_SOURCE_COMMIT="$(git rev-parse HEAD)"

  run_real_device_performance_measurement.sh \
    --mode physical-cohort \
    --cohort-kind <baseline|candidate> \
    --server-url <url> \
    --expected-build-sha <sha> \
    --device-udid <udid> \
    --app-path <path-to-app> \
    --flow-id <id> \
    --screen-id <screen-marker-id> \
    --primary-route <server-route> \
    --cohort-id <id> \
    --seed-prefix <prefix> \
    --network-interface <name> \
    --output <path> --raw-dir <private-path> \
    [--optimization-diff-digest <none|sha256:digest>] \
    [--cache-namespace <id>] [--request-expectation <observed|cache-hit>] [--cache-key <key>]

The default mode is simulator-readiness for backward compatibility.
EOF
}

fail() {
  echo "Performance measurement runner failed: $*" >&2
  exit 1
}

mode="simulator-readiness"
server_url=""
expected_build_sha=""
simulator_udid=""
device_udid=""
app_path=""
output=""
run_id=""
flow_id=""
screen_id=""
primary_route=""
cohort_id=""
iteration_id=""
seed=""
timeout_seconds="30"
settle_seconds="2"
bundle_id="com.parkminseo.TnTTestingLab"
raw_dir_override=""
cohort_kind=""
seed_prefix=""
network_interface=""
optimization_diff_digest=""
cache_namespace=""
request_expectation="observed"
cache_key=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode) mode="${2:-}"; shift 2 ;;
    --server-url) server_url="${2:-}"; shift 2 ;;
    --expected-build-sha) expected_build_sha="${2:-}"; shift 2 ;;
    --simulator-udid) simulator_udid="${2:-}"; shift 2 ;;
    --device-udid) device_udid="${2:-}"; shift 2 ;;
    --app-path) app_path="${2:-}"; shift 2 ;;
    --output) output="${2:-}"; shift 2 ;;
    --run-id) run_id="${2:-}"; shift 2 ;;
    --flow-id) flow_id="${2:-}"; shift 2 ;;
    --screen-id) screen_id="${2:-}"; shift 2 ;;
    --primary-route) primary_route="${2:-}"; shift 2 ;;
    --cohort-id) cohort_id="${2:-}"; shift 2 ;;
    --iteration-id) iteration_id="${2:-}"; shift 2 ;;
    --seed) seed="${2:-}"; shift 2 ;;
    --timeout-seconds) timeout_seconds="${2:-}"; shift 2 ;;
    --settle-seconds) settle_seconds="${2:-}"; shift 2 ;;
    --bundle-id) bundle_id="${2:-}"; shift 2 ;;
    --raw-dir) raw_dir_override="${2:-}"; shift 2 ;;
    --cohort-kind) cohort_kind="${2:-}"; shift 2 ;;
    --seed-prefix) seed_prefix="${2:-}"; shift 2 ;;
    --network-interface) network_interface="${2:-}"; shift 2 ;;
    --optimization-diff-digest) optimization_diff_digest="${2:-}"; shift 2 ;;
    --cache-namespace) cache_namespace="${2:-}"; shift 2 ;;
    --request-expectation) request_expectation="${2:-}"; shift 2 ;;
    --cache-key) cache_key="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
  esac
done

case "$mode" in
  simulator-readiness|physical-screening|physical-cohort) ;;
  *) fail "unsupported mode: $mode" ;;
esac

for command in awk curl git jq shasum xcodebuild xcrun; do
  command -v "$command" >/dev/null || fail "missing command: $command"
done

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
validator="$repo_root/scripts/validate_performance_measurement_artifacts.sh"

require_value() {
  local name="$1"
  local value="$2"
  [[ -n "$value" ]] || fail "missing required option: $name"
}

verify_server_identity() {
  local health_json
  health_json="$(curl --fail --silent --show-error "$server_url/__health")"
  jq -e \
    --arg build_sha "$expected_build_sha" \
    '.ok == true and
     .service == "tnt-caching-fixture-server" and
     .buildSha == $build_sha and
     .fixtureVersion == "natural-measurement-v1" and
     .metricsSchemaVersion == 2' \
    <<<"$health_json" >/dev/null || fail "server identity mismatch"
  printf '%s' "$health_json"
}

run_simulator_readiness() {
  require_value --server-url "$server_url"
  require_value --expected-build-sha "$expected_build_sha"
  require_value --simulator-udid "$simulator_udid"
  require_value --output "$output"
  command -v base64 >/dev/null || fail "missing command: base64"

  [[ -n "$run_id" ]] || run_id="performance-measurement-readiness-$(date +%s)"
  local log_file="${output}.xcodebuild.log"
  local simulator_output="/tmp/tnt-performance-measurement-simulator-readiness.json"
  local baseline_revision
  baseline_revision="$(git -C "$repo_root" rev-parse HEAD)"
  local environment_keys=(
    TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL
    TNT_PERFORMANCE_MEASUREMENT_EXPECTED_SERVER_BUILD_SHA
    TNT_PERFORMANCE_MEASUREMENT_BASELINE_CODE_REVISION
    TNT_PERFORMANCE_MEASUREMENT_APP_COMMIT
    TNT_PERFORMANCE_MEASUREMENT_OUTPUT
    TNT_PERFORMANCE_MEASUREMENT_RUN_ID
  )

  cleanup_simulator() {
    local key
    for key in "${environment_keys[@]}"; do
      xcrun simctl spawn "$simulator_udid" launchctl unsetenv "$key" >/dev/null 2>&1 || true
    done
  }
  trap cleanup_simulator EXIT

  verify_server_identity >/dev/null
  xcrun simctl boot "$simulator_udid" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$simulator_udid" -b
  xcrun simctl spawn "$simulator_udid" launchctl setenv TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL "$server_url"
  xcrun simctl spawn "$simulator_udid" launchctl setenv TNT_PERFORMANCE_MEASUREMENT_EXPECTED_SERVER_BUILD_SHA "$expected_build_sha"
  xcrun simctl spawn "$simulator_udid" launchctl setenv TNT_PERFORMANCE_MEASUREMENT_BASELINE_CODE_REVISION "$baseline_revision"
  xcrun simctl spawn "$simulator_udid" launchctl setenv TNT_PERFORMANCE_MEASUREMENT_APP_COMMIT "$baseline_revision"
  xcrun simctl spawn "$simulator_udid" launchctl setenv TNT_PERFORMANCE_MEASUREMENT_OUTPUT "$simulator_output"
  xcrun simctl spawn "$simulator_udid" launchctl setenv TNT_PERFORMANCE_MEASUREMENT_RUN_ID "$run_id"

  mkdir -p "$(dirname "$output")"
  (
    cd "$repo_root"
    xcodebuild test \
      -workspace TnT/TNT.xcworkspace \
      -scheme PresentationPerformanceTests \
      -destination "platform=iOS Simulator,id=$simulator_udid" \
      "-only-testing:PresentationPerformanceTests/RealDevicePerformanceMeasurementTests/test_realDeviceMeasurementSimulatorReadiness_recordsServerIdentityLifecycleAndCorrelation" \
      "-only-testing:PresentationPerformanceTests/RealDevicePerformanceMeasurementTests/test_realDeviceMeasurementRunCleanup_deletesRunAfterCreateResponseDecodeFailure" \
      'OTHER_SWIFT_FLAGS=$(inherited) -DTNT_REAL_DEVICE_PERFORMANCE_MEASUREMENT' \
      ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS=NO \
      ASSETCATALOG_COMPILER_GENERATE_ASSET_SYMBOLS=NO \
      > "$log_file" 2>&1
  )

  local artifact_base64
  artifact_base64="$(sed -n 's/^TNT_PERFORMANCE_MEASUREMENT_SIMULATOR_READINESS_BASE64 //p' "$log_file" | tail -1)"
  [[ -n "$artifact_base64" ]] || fail "readiness artifact was not emitted; inspect $log_file"
  printf '%s' "$artifact_base64" | base64 --decode > "$output"
  "$validator" --stage readiness --artifact "$output"
  echo "Performance measurement readiness artifact: $output"
  cleanup_simulator
  trap - EXIT
}

run_physical_screening() {
  require_value --server-url "$server_url"
  require_value --expected-build-sha "$expected_build_sha"
  require_value --device-udid "$device_udid"
  require_value --app-path "$app_path"
  require_value --flow-id "$flow_id"
  require_value --screen-id "$screen_id"
  require_value --primary-route "$primary_route"
  require_value --cohort-id "$cohort_id"
  require_value --iteration-id "$iteration_id"
  require_value --seed "$seed"
  require_value --output "$output"
  [[ -d "$app_path" ]] || fail "app bundle not found: $app_path"
  [[ "$timeout_seconds" =~ ^[0-9]+$ ]] && (( timeout_seconds > 0 )) || fail "timeout must be a positive integer"
  [[ "$settle_seconds" =~ ^[0-9]+$ ]] || fail "settle seconds must be a non-negative integer"
  [[ "$request_expectation" == "observed" || "$request_expectation" == "cache-hit" ]] || fail "request expectation must be observed or cache-hit"
  if [[ "$request_expectation" == "cache-hit" ]]; then
    require_value --cache-namespace "$cache_namespace"
    require_value --cache-key "$cache_key"
  fi
  [[ -n "$run_id" ]] || run_id="performance-measurement-screening-$(date +%s)-$iteration_id"

  local raw_dir="${raw_dir_override:-${output%.json}.raw}"
  local console_log="$raw_dir/console.log"
  local create_json="$raw_dir/create.json"
  local reset_json="$raw_dir/reset.json"
  local metrics_json="$raw_dir/metrics.json"
  local health_json="$raw_dir/health.json"
  local install_json="$raw_dir/install.json"
  local performance_json="$raw_dir/performance-events.json"
  local delete_json="$raw_dir/delete.json"
  local deleted_lookup="$raw_dir/deleted-lookup.json"
  local console_pid=""
  local run_created="false"

  mkdir -p "$raw_dir" "$(dirname "$output")"

  cleanup_physical() {
    if [[ -n "$console_pid" ]] && kill -0 "$console_pid" >/dev/null 2>&1; then
      kill -TERM "$console_pid" >/dev/null 2>&1 || true
      wait "$console_pid" >/dev/null 2>&1 || true
    fi
    if [[ "$run_created" == "true" ]]; then
      curl --silent --show-error -X DELETE "$server_url/__scenario?runId=$run_id" >/dev/null 2>&1 || true
    fi
  }
  trap cleanup_physical EXIT

  verify_server_identity > "$health_json"
  xcrun devicectl device install app \
    --device "$device_udid" \
    "$app_path" \
    --json-output "$install_json" \
    --log-output "$raw_dir/install.log" >/dev/null

  curl --fail --silent --show-error \
    -X POST "$server_url/__scenario" \
    -H 'Content-Type: application/json' \
    --data "$(jq -nc \
      --arg runId "$run_id" \
      --arg seed "$seed" \
      '{runId:$runId,profile:"realistic-repeat",seed:$seed,setActive:false}')" \
    > "$create_json"
  run_created="true"
  curl --fail --silent --show-error \
    -X POST "$server_url/__metrics/reset" \
    -H 'Content-Type: application/json' \
    --data "$(jq -nc --arg runId "$run_id" '{runId:$runId}')" \
    > "$reset_json"

  local environment_json
  environment_json="$(jq -nc \
    --arg base "$server_url" \
    --arg run "$run_id" \
    --arg cohort "$cohort_id" \
    --arg flow "$flow_id" \
    --arg iteration "$iteration_id" \
    --arg cacheNamespace "$cache_namespace" \
    '{
      TNT_PERFORMANCE_MEASUREMENT_REMOTE_BASE_URL:$base,
      TNT_PERFORMANCE_MEASUREMENT_RUN_ID:$run,
      TNT_PERFORMANCE_MEASUREMENT_COHORT_ID:$cohort,
      TNT_PERFORMANCE_MEASUREMENT_FLOW_ID:$flow,
      TNT_PERFORMANCE_MEASUREMENT_ITERATION_ID:$iteration,
      TNT_PERFORMANCE_METRICS:"1"
    } + (if $cacheNamespace == "" then {} else {TNT_PERFORMANCE_MEASUREMENT_CACHE_NAMESPACE:$cacheNamespace} end)')"

  xcrun devicectl device process launch \
    --device "$device_udid" \
    --terminate-existing \
    --console \
    --environment-variables "$environment_json" \
    "$bundle_id" > "$console_log" 2>&1 &
  console_pid=$!

  local deadline=$((SECONDS + timeout_seconds))
  local markers_ready="false"
  while (( SECONDS < deadline )); do
    if sed -n 's/^TNT_PERF //p' "$console_log" | jq -ecs \
      --arg screen "$screen_id" '
        ([.[] | select(.kind == "screen" and .screen == $screen and .name == "appear")] | length) == 1 and
        ([.[] | select(.kind == "screen" and .screen == $screen and .name == "content_ready")] | length) == 1
      ' >/dev/null 2>&1; then
      markers_ready="true"
      break
    fi
    sleep 1
  done

  if [[ "$markers_ready" != "true" ]]; then
    fail "screen markers were not captured within ${timeout_seconds}s; inspect $console_log"
  fi

  sleep "$settle_seconds"

  kill -TERM "$console_pid" >/dev/null 2>&1 || true
  wait "$console_pid" >/dev/null 2>&1 || true
  console_pid=""

  sed -n 's/^TNT_PERF //p' "$console_log" | jq -cs '.' > "$performance_json"
  curl --fail --silent --show-error "$server_url/__metrics?runId=$run_id" > "$metrics_json"

  local appear_ms
  local content_ready_ms
  local marker_value_ms
  appear_ms="$(jq -r --arg screen "$screen_id" '[.[] | select(.kind == "screen" and .screen == $screen and .name == "appear")][0]["screen.timestamp_ms"] | tonumber' "$performance_json")"
  content_ready_ms="$(jq -r --arg screen "$screen_id" '[.[] | select(.kind == "screen" and .screen == $screen and .name == "content_ready")][0]["screen.timestamp_ms"] | tonumber' "$performance_json")"
  marker_value_ms=$((content_ready_ms - appear_ms))
  (( marker_value_ms > 0 )) || fail "content_ready must occur after appear"

  local request_id
  request_id="$(jq -r --arg route "$primary_route" '[.requests[] | select(.route == $route)][0].requestId // empty' "$metrics_json")"
  local client_received_body_bytes
  if [[ "$request_expectation" == "observed" ]]; then
    [[ -n "$request_id" ]] || fail "primary route was not observed: $primary_route"
    client_received_body_bytes="$(jq -r --arg request_id "$request_id" '[.[] | select(.kind == "network" and .name == "network.request.success" and .["fixture.request_id"] == $request_id)][0]["client.received_body_bytes"] // empty' "$performance_json")"
    [[ "$client_received_body_bytes" =~ ^[0-9]+$ ]] && (( client_received_body_bytes > 0 )) || fail "client bytes missing for request $request_id"
  else
    [[ -z "$request_id" ]] || fail "primary route must not be requested on cache hit: $primary_route"
    jq -e --arg key "$cache_key" '
      any(.[];
        .kind == "repository_cache" and
        .["cache.key"] == $key and
        .["cache.outcome"] == "fresh_hit" and
        .name == "fresh_hit"
      )
    ' "$performance_json" >/dev/null || fail "fresh cache hit was not observed for key: $cache_key"
    client_received_body_bytes="0"
  fi

  curl --fail --silent --show-error -X DELETE "$server_url/__scenario?runId=$run_id" > "$delete_json"
  run_created="false"
  local delete_status
  delete_status="$(curl --silent --show-error -o "$deleted_lookup" -w '%{http_code}' "$server_url/__scenario?runId=$run_id")"
  [[ "$delete_status" == "404" ]] || fail "run cleanup lookup must return 404, got $delete_status"

  local app_commit
  local device_id_hash
  local generated_at
  app_commit="$(git -C "$repo_root" rev-parse HEAD)"
  device_id_hash="sha256:$(printf '%s' "$device_udid" | shasum -a 256 | awk '{print $1}')"
  generated_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  jq -n \
    --arg generatedAt "$generated_at" \
    --arg appCommit "$app_commit" \
    --arg bundleId "$bundle_id" \
    --arg deviceIdHash "$device_id_hash" \
    --arg cohortId "$cohort_id" \
    --arg iterationId "$iteration_id" \
    --arg flowId "$flow_id" \
    --arg screenId "$screen_id" \
    --arg runId "$run_id" \
    --arg seed "$seed" \
    --argjson settleSeconds "$settle_seconds" \
    --arg primaryRoute "$primary_route" \
    --arg requestExpectation "$request_expectation" \
    --arg cacheKey "$cache_key" \
    --arg requestId "$request_id" \
    --argjson markerValueMs "$marker_value_ms" \
    --argjson clientBytes "$client_received_body_bytes" \
    --slurpfile health "$health_json" \
    --slurpfile create "$create_json" \
    --slurpfile metrics "$metrics_json" \
    --slurpfile performance "$performance_json" '
      ($requestExpectation == "observed") as $requestObserved |
      ($metrics[0].requests | map(select(.requestId == $requestId)) | .[0]) as $request |
      {
        stage:"screening",
        evidenceClass:"physical-device-screening",
        sealed:false,
        physicalDevicePerformanceClaim:false,
        cacheToPixelClaim:false,
        generatedAt:$generatedAt,
        app:{commit:$appCommit,bundleId:$bundleId,buildConfiguration:"Release",measurementFlag:true},
        device:{idHash:$deviceIdHash},
        server:$health[0],
        scenario:{profile:"realistic-repeat",manifestId:$create[0].scenario.manifestId,settleSeconds:$settleSeconds},
        iteration:{
          cohortId:$cohortId,
          iterationId:$iterationId,
          flowId:$flowId,
          screenId:$screenId,
          runId:$runId,
          seed:$seed,
          metric:"contentReadyMarkerMs",
          value:$markerValueMs,
          request:(if $requestObserved then {
              observed:true,
              responseRequestId:$requestId,
              metricsRequestId:$request.requestId,
              route:$primaryRoute,
              statusCode:$request.statusCode,
              terminationReason:$request.terminationReason,
              serverResponseBytes:$request.responseBytes,
              serverActualBodyBytesWritten:$request.actualBodyBytesWritten,
              clientReceivedBodyBytes:$clientBytes
            } else {
              observed:false,
              responseRequestId:null,
              metricsRequestId:null,
              route:$primaryRoute,
              statusCode:null,
              terminationReason:"not-requested",
              serverResponseBytes:0,
              serverActualBodyBytesWritten:0,
              clientReceivedBodyBytes:0
            } end),
          cache:(if $requestObserved then null else {key:$cacheKey,outcome:"fresh_hit"} end),
          requestCount:$metrics[0].summary.requestCount,
          responseBytes:$metrics[0].summary.responseBytes,
          runDeleted:true
        },
        performanceEvents:$performance[0]
      }
    ' > "$output"

  jq -e \
    --arg run_id "$run_id" \
    --arg route "$primary_route" '
      .stage == "screening" and
      .evidenceClass == "physical-device-screening" and
      .physicalDevicePerformanceClaim == false and
      .cacheToPixelClaim == false and
      .iteration.runId == $run_id and
      .iteration.metric == "contentReadyMarkerMs" and
      .iteration.value > 0 and
      .iteration.request.route == $route and
      (if .iteration.request.observed then
        .iteration.request.responseRequestId == .iteration.request.metricsRequestId and
        .iteration.request.statusCode == 200 and
        .iteration.request.terminationReason == "finish"
      else
        .iteration.request.responseRequestId == null and
        .iteration.request.metricsRequestId == null and
        .iteration.request.statusCode == null and
        .iteration.request.terminationReason == "not-requested" and
        .iteration.cache.outcome == "fresh_hit"
      end) and
      .iteration.runDeleted == true
    ' "$output" >/dev/null || fail "physical screening artifact validation failed"

  echo "Performance measurement physical screening artifact: $output"
  jq '{runId:.iteration.runId,flowId:.iteration.flowId,metric:.iteration.metric,value:.iteration.value,request:.iteration.request}' "$output"
  trap - EXIT
}

run_physical_cohort() {
  require_value --cohort-kind "$cohort_kind"
  require_value --server-url "$server_url"
  require_value --expected-build-sha "$expected_build_sha"
  require_value --device-udid "$device_udid"
  require_value --app-path "$app_path"
  require_value --flow-id "$flow_id"
  require_value --screen-id "$screen_id"
  require_value --primary-route "$primary_route"
  require_value --cohort-id "$cohort_id"
  require_value --seed-prefix "$seed_prefix"
  require_value --network-interface "$network_interface"
  require_value --output "$output"
  require_value --raw-dir "$raw_dir_override"
  [[ "$cohort_kind" == "baseline" || "$cohort_kind" == "candidate" ]] || fail "cohort kind must be baseline or candidate"
  [[ "$request_expectation" == "observed" || "$request_expectation" == "cache-hit" ]] || fail "request expectation must be observed or cache-hit"
  if [[ "$request_expectation" == "cache-hit" ]]; then
    [[ "$cohort_kind" == "candidate" ]] || fail "cache-hit cohort is only valid for candidate"
    require_value --cache-namespace "$cache_namespace"
    require_value --cache-key "$cache_key"
  fi

  if [[ "$cohort_kind" == "baseline" ]]; then
    [[ -z "$optimization_diff_digest" || "$optimization_diff_digest" == "none" ]] || fail "baseline optimization digest must be none"
    optimization_diff_digest="none"
  else
    [[ "$optimization_diff_digest" =~ ^sha256:[0-9a-f]{64}$ ]] || fail "candidate requires a sha256 optimization diff digest"
  fi

  local cohort_output="$output"
  local cohort_raw_dir="$raw_dir_override"
  local device_details="$cohort_raw_dir/device-details.json"
  local device_log="$cohort_raw_dir/device-details.log"
  local canonical_device_udid
  local device_id_hash
  local app_executable_name
  local app_executable_path
  local app_executable_digest
  local app_commit
  local repository_commit
  local source_status
  local iteration_number
  local iteration_suffix
  local iteration_output
  local iteration_paths=()

  source_status="$(git -C "$repo_root" status --porcelain --untracked-files=all -- . ':(exclude)Artifacts/**')"
  [[ -z "$source_status" ]] || fail "physical cohort requires a clean source worktree outside Artifacts"
  repository_commit="$(git -C "$repo_root" rev-parse HEAD)"

  mkdir -p "$cohort_raw_dir" "$(dirname "$cohort_output")"
  verify_server_identity >/dev/null
  xcrun devicectl device info details \
    --device "$device_udid" \
    --json-output "$device_details" \
    --log-output "$device_log" >/dev/null
  jq -e '
    .result.deviceProperties.bootState == "booted" and
    .result.deviceProperties.developerModeStatus == "enabled" and
    .result.deviceProperties.ddiServicesAvailable == true and
    .result.hardwareProperties.reality == "physical" and
    (.result.hardwareProperties.udid | length) > 0 and
    (.result.hardwareProperties.marketingName | length) > 0 and
    (.result.deviceProperties.osVersionNumber | length) > 0
  ' "$device_details" >/dev/null || fail "physical device provenance is incomplete"

  canonical_device_udid="$(jq -r '.result.hardwareProperties.udid' "$device_details")"
  device_id_hash="sha256:$(printf '%s' "$canonical_device_udid" | shasum -a 256 | awk '{print $1}')"
  app_executable_name="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app_path/Info.plist")"
  app_executable_path="$app_path/$app_executable_name"
  [[ -f "$app_executable_path" ]] || fail "app executable not found: $app_executable_path"
  app_executable_digest="sha256:$(shasum -a 256 "$app_executable_path" | awk '{print $1}')"
  app_commit="$(/usr/libexec/PlistBuddy -c 'Print :TNTSourceCommit' "$app_path/Info.plist" 2>/dev/null || true)"
  [[ "$app_commit" =~ ^[0-9a-f]{40}$ ]] || fail "app bundle is missing a valid TNTSourceCommit; build with TNT_SOURCE_COMMIT=$repository_commit"
  [[ "$app_commit" == "$repository_commit" ]] || fail "app source commit does not match repository HEAD"

  for iteration_number in 1 2 3 4 5; do
    iteration_suffix="$(printf '%02d' "$iteration_number")"
    iteration_id="$cohort_kind-iteration-$iteration_suffix"
    seed="$seed_prefix-$iteration_suffix"
    iteration_output="$cohort_raw_dir/iteration-$iteration_suffix.json"
    output="$iteration_output"
    raw_dir_override="$cohort_raw_dir/iteration-$iteration_suffix.raw"
    run_id=""
    run_physical_screening
    iteration_paths+=("$iteration_output")
  done

  output="$cohort_output"
  raw_dir_override="$cohort_raw_dir"
  jq -s \
    --slurpfile device "$device_details" \
    --arg stage "$cohort_kind" \
    --arg cohortId "$cohort_id" \
    --arg flowId "$flow_id" \
    --arg primaryRoute "$primary_route" \
    --arg networkInterface "$network_interface" \
    --arg appCommit "$app_commit" \
    --arg repositoryCommit "$repository_commit" \
    --arg deviceIdHash "$device_id_hash" \
    --arg appExecutableDigest "$app_executable_digest" \
    --arg optimizationDiffDigest "$optimization_diff_digest" '
      def nonempty: type == "string" and length > 0;
      def thermalRank($state): {nominal:0,fair:1,serious:2,critical:3}[$state] // 4;
      . as $runs |
      ($runs[0].scenario.manifestId) as $manifestDigest |
      ($runs | map(.iteration.value)) as $samples |
      ($runs | map(.iteration.seed)) as $seeds |
      ($device[0].result.hardwareProperties.marketingName) as $deviceModel |
      ($device[0].result.deviceProperties.osVersionNumber) as $osVersion |
      {
        stage:$stage,
        evidenceClass:"physical-device",
        sealed:true,
        failedCohorts:[],
        sourceAttestation:{
          method:"embedded-commit-clean-worktree-v1",
          embeddedCommit:$appCommit,
          repositoryCommit:$repositoryCommit,
          worktreeClean:true
        },
        cohort:{
          cohortId:$cohortId,
          metric:"contentReadyMarkerMs",
          attemptCount:5,
          successCount:5,
          failures:[],
          seeds:$seeds,
          rawSamples:$samples,
          summary:{p50:($samples|sort|.[2])},
          iterations:[
            $runs[] |
            . as $run |
            ([.performanceEvents[] | select(.kind == "screen" and .screen == $run.iteration.screenId and .name == "appear")][0]) as $appear |
            ([.performanceEvents[] | select(.kind == "screen" and .screen == $run.iteration.screenId and .name == "content_ready")][0]) as $ready |
            ([$appear["device.thermal_state"],$ready["device.thermal_state"]] | sort_by(thermalRank(.)) | last) as $thermalState |
            {
              iterationId:.iteration.iterationId,
              runId:.iteration.runId,
              flowId:$flowId,
              metric:.iteration.metric,
              seed:.iteration.seed,
              value:.iteration.value,
              manifestId:.scenario.manifestId,
              normalizedManifestDigest:.scenario.manifestId,
              scenarioProfile:.scenario.profile,
              appCommit:$appCommit,
              appExecutableDigest:$appExecutableDigest,
              buildConfiguration:.app.buildConfiguration,
              device:{idHash:$deviceIdHash,model:$deviceModel,osVersion:$osVersion},
              server:{buildSha:.server.buildSha,fixtureVersion:.server.fixtureVersion,metricsSchemaVersion:.server.metricsSchemaVersion},
              network:{profile:"natural",interface:$networkInterface},
              observedCovariate:{
                batteryPercent:($appear["device.battery_percent"]|tonumber),
                thermalState:$thermalState,
                startedAt:$appear["screen.timestamp"],
                endedAt:$ready["screen.timestamp"],
                networkInterface:$networkInterface
              },
              request:.iteration.request,
              cache:.iteration.cache,
              runDeleted:.iteration.runDeleted
            }
          ]
        },
        comparator:{
          mustEqual:{
            appExecutableDigest:$appExecutableDigest,
            deviceModel:$deviceModel,
            deviceIdHash:$deviceIdHash,
            osVersion:$osVersion,
            buildConfiguration:"Release",
            serverBuildSha:$runs[0].server.buildSha,
            fixtureVersion:$runs[0].server.fixtureVersion,
            flowId:$flowId,
            primaryRoute:$primaryRoute,
            metricsSchemaVersion:$runs[0].server.metricsSchemaVersion,
            manifestDigest:$manifestDigest,
            scenarioProfile:"realistic-repeat",
            networkProfile:"natural"
          },
          intentionalVariant:{cohortKind:$stage,appCommit:$appCommit,optimizationDiffDigest:$optimizationDiffDigest},
          observedCovariateKeys:["batteryPercent","endedAt","networkInterface","startedAt","thermalState"]
        }
      }
    ' "${iteration_paths[@]}" > "$cohort_output"

  "$validator" --stage "$cohort_kind" --artifact "$cohort_output"
  echo "Performance measurement physical $cohort_kind cohort: $cohort_output"
  jq '{stage,cohort:{cohortId:.cohort.cohortId,rawSamples:.cohort.rawSamples,p50:.cohort.summary.p50},comparator:.comparator.mustEqual}' "$cohort_output"
}

case "$mode" in
  simulator-readiness) run_simulator_readiness ;;
  physical-screening) run_physical_screening ;;
  physical-cohort) run_physical_cohort ;;
esac
