#!/usr/bin/env bash

set -euo pipefail

usage() {
  cat >&2 <<'USAGE'
Usage: validate_performance_measurement_artifacts.sh \
  --stage <readiness|baseline|decision|candidate|closeout> \
  [--artifact <path>] [--artifact-dir <path>]
USAGE
}

fail() {
  echo "FAIL $stage: $*" >&2
  exit 1
}

stage=""
artifact=""
artifact_dir="${TNT_PERFORMANCE_MEASUREMENT_ARTIFACT_DIR:-}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --stage) stage="${2:-}"; shift 2 ;;
    --artifact) artifact="${2:-}"; shift 2 ;;
    --artifact-dir) artifact_dir="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
  esac
done

case "$stage" in
  readiness|baseline|decision|candidate|closeout) ;;
  "") usage; exit 2 ;;
  *) echo "Unsupported stage: $stage" >&2; usage; exit 2 ;;
esac

if [[ -z "$artifact_dir" ]]; then
  repo_root="$(cd "$(dirname "$0")/.." && pwd)"
  artifact_dir="$repo_root/Artifacts/PerformanceMeasurement"
fi

command -v jq >/dev/null || fail "jq is required"

if [[ -z "$artifact" ]]; then
  artifact="$artifact_dir/$stage.json"
fi
[[ -f "$artifact" ]] || fail "missing artifact: $artifact (stage unfinished)"
jq empty "$artifact" >/dev/null 2>&1 || fail "invalid JSON: $artifact"

validate_readiness() {
  local file="$1"
  jq -e '
    def sha40: type == "string" and test("^[0-9a-f]{40}$");
    def digest: type == "string" and test("^sha256:[0-9a-f]{64}$");
    .evidenceClass == "simulator-dry-run" and
    .physicalDevicePerformanceClaim == false and
    .cacheToPixelClaim == false and
    (.appCommit | sha40) and
    (.revisionGate.baselineCodeRevision | sha40) and
    .appCommit == .revisionGate.baselineCodeRevision and
    .revisionGate.frozen == true and
    (.revisionGate.measurementOnlyAllowlist | sort) == ([
      "TnT/Projects/Data/Sources/Network/Foundation/NetworkObservabilityClient.swift",
      "TnT/Projects/Data/Sources/Network/NetworkService.swift",
      "TnT/Projects/Data/Sources/Network/Service/Config/Config.swift",
      "TnT/Projects/Data/Tests/Network/Service/NetworkServicePolicyTests.swift",
      "TnT/Projects/Presentation/Sources/Coordinator/AppFlow/AppFlowCoordinatorFeature.swift",
      "TnT/Projects/Presentation/Sources/Performance/ScreenPerformanceMetricsRecorder.swift",
      "TnT/Projects/Presentation/Tests/Performance/RealDevicePerformanceMeasurementTests.swift",
      "TnT/Tuist/Config/Info.plist",
      "scripts/fixtures/performance-measurement",
      "scripts/run_real_device_performance_measurement.sh",
      "scripts/validate_performance_measurement_artifacts.sh"
    ] | sort) and
    .server.ok == true and
    .server.service == "tnt-caching-fixture-server" and
    (.server.buildSha | sha40) and
    .server.fixtureVersion == "natural-measurement-v1" and
    .server.metricsSchemaVersion == 2 and
    (.serverExpectation.buildSha | sha40) and
    .serverExpectation.buildSha == .server.buildSha and
    .serverExpectation.fixtureVersion == .server.fixtureVersion and
    .serverExpectation.metricsSchemaVersion == .server.metricsSchemaVersion and
    .measurementContract == {
      "id": "performance-measurement-contract-v1",
      "schemaVersion": 1,
      "beginEvent": {
        "name": "appear",
        "ownerLayer": "presentation-reducer",
        "meaning": "reducer-received-screen-appear"
      },
      "endEvent": {
        "name": "content_ready",
        "ownerLayer": "presentation-reducer",
        "meaning": "reducer-applied-content-state"
      },
      "markerMetricName": "contentReadyMarkerMs",
      "presentationEvidence": {
        "eventName": "view_presented",
        "ownerLayer": "view-ui-layer",
        "status": "not-captured",
        "requiredForCacheToPixelClaim": true
      },
      "failurePolicy": {
        "missing": "iteration-fail",
        "duplicate": "iteration-fail",
        "outOfOrder": "iteration-fail",
        "zeroSubstitution": false
      }
    } and
    ((.run.runId | type) == "string" and (.run.runId | length) > 0) and
    ((.run.seed | type) == "string" and (.run.seed | length) > 0) and
    (.run.manifestId | digest) and
    .run.initialScenarioState == "cold" and
    .run.revisitedScenarioState == "revisit" and
    .run.scenarioTimeMs == 90000 and
    .run.deleted == true and
    ((.correlation.responseRequestId | type) == "string" and (.correlation.responseRequestId | length) > 0) and
    .correlation.responseRequestId == .correlation.metricsRequestId and
    .correlation.route == "GET /members" and
    .correlation.statusCode == 200 and
    .correlation.terminationReason == "finish" and
    (.correlation.serverResponseBytes | numbers) > 0 and
    (.correlation.serverActualBodyBytesWritten | numbers) > 0 and
    (.correlation.clientReceivedBodyBytes | numbers) > 0
  ' "$file" >/dev/null || fail "readiness identity, revision, manifest, measurement contract, lifecycle, correlation, or claim boundary mismatch"
}

validate_cohort() {
  local expected_stage="$1"
  local file="$2"
  jq -e --arg expected_stage "$expected_stage" '
    def sha40: type == "string" and test("^[0-9a-f]{40}$");
    def digest: type == "string" and test("^sha256:[0-9a-f]{64}$");
    def nonempty: type == "string" and length > 0;
    def metricName: type == "string" and test("^[A-Za-z][A-Za-z0-9._-]{0,63}$");
    def exactMustEqualKeys: keys == ([
      "appExecutableDigest", "buildConfiguration", "deviceIdHash", "deviceModel", "fixtureVersion", "flowId",
      "manifestDigest", "metricsSchemaVersion", "networkProfile", "osVersion", "primaryRoute",
      "scenarioProfile", "serverBuildSha"
    ] | sort);
    def exactCovariateKeys: sort == ([
      "batteryPercent", "endedAt", "networkInterface", "startedAt", "thermalState"
    ] | sort);
    def uniqueNonempty($values):
      ($values | length) == 5 and
      all($values[]; nonempty) and
      ($values | unique | length) == 5;
    def requestObserved:
      if (.request | has("observed")) then .request.observed else true end;
    . as $root |
    .stage == $expected_stage and
    .evidenceClass == "physical-device" and
    .sealed == true and
    (.failedCohorts | type) == "array" and
    (.sourceAttestation | keys) == ([
      "embeddedCommit", "method", "repositoryCommit", "worktreeClean"
    ] | sort) and
    .sourceAttestation.method == "embedded-commit-clean-worktree-v1" and
    (.sourceAttestation.embeddedCommit | sha40) and
    (.sourceAttestation.repositoryCommit | sha40) and
    .sourceAttestation.embeddedCommit == .sourceAttestation.repositoryCommit and
    .sourceAttestation.embeddedCommit == .comparator.intentionalVariant.appCommit and
    .sourceAttestation.worktreeClean == true and
    (.cohort.cohortId | nonempty) and
    (.cohort.metric | metricName) and
    .cohort.attemptCount == 5 and
    .cohort.successCount == 5 and
    (.cohort.failures | type) == "array" and
    (.cohort.failures | length) == 0 and
    (.cohort.seeds | type) == "array" and
    (.cohort.seeds | length) == 5 and
    uniqueNonempty(.cohort.seeds) and
    (.cohort.rawSamples | type) == "array" and
    (.cohort.rawSamples | length) == 5 and
    all(.cohort.rawSamples[]; type == "number" and . > 0) and
    (.cohort.summary.p50 | type) == "number" and
    .cohort.summary.p50 == (.cohort.rawSamples | sort | .[2]) and
    (.cohort.iterations | type) == "array" and
    (.cohort.iterations | length) == 5 and
    .cohort.rawSamples == [.cohort.iterations[].value] and
    .cohort.seeds == [.cohort.iterations[].seed] and
    uniqueNonempty([.cohort.iterations[].iterationId]) and
    uniqueNonempty([.cohort.iterations[].runId]) and
    ([.cohort.iterations[] | requestObserved] | unique | length) == 1 and
    (if all(.cohort.iterations[]; requestObserved) then
       uniqueNonempty([.cohort.iterations[].request.responseRequestId])
     else
       all(.cohort.iterations[]; .request.responseRequestId == null)
     end) and
    (if $expected_stage == "baseline" then
       all(.cohort.iterations[]; requestObserved == true)
     else true end) and
    (.comparator.mustEqual | type) == "object" and
    (.comparator.mustEqual | exactMustEqualKeys) and
    (.comparator.mustEqual.appExecutableDigest | digest) and
    (.comparator.mustEqual.deviceIdHash | digest) and
    (.comparator.mustEqual.serverBuildSha | sha40) and
    .comparator.mustEqual.fixtureVersion == "natural-measurement-v1" and
    .comparator.mustEqual.metricsSchemaVersion == 2 and
    (.comparator.mustEqual.manifestDigest | digest) and
    .comparator.mustEqual.scenarioProfile == "realistic-repeat" and
    (.comparator.mustEqual.deviceModel | nonempty) and
    (.comparator.mustEqual.osVersion | nonempty) and
    .comparator.mustEqual.buildConfiguration == "Release" and
    .comparator.mustEqual.networkProfile == "natural" and
    (.comparator.mustEqual.flowId | nonempty) and
    (.comparator.mustEqual.primaryRoute | nonempty) and
    (.comparator.intentionalVariant | keys) == ([
      "appCommit", "cohortKind", "optimizationDiffDigest"
    ] | sort) and
    .comparator.intentionalVariant.cohortKind == $expected_stage and
    (.comparator.intentionalVariant.appCommit | sha40) and
    (if $expected_stage == "baseline" then
       .comparator.intentionalVariant.optimizationDiffDigest == "none"
     else
       (.comparator.intentionalVariant.optimizationDiffDigest | digest)
     end) and
    (.comparator.observedCovariateKeys | exactCovariateKeys) and
    all(.cohort.iterations[];
      requestObserved as $requestObserved |
      (.iterationId | nonempty) and
      (.runId | nonempty) and
      (.flowId | nonempty) and
      .flowId == $root.comparator.mustEqual.flowId and
      (.seed | nonempty) and
      (.metric | metricName) and
      .metric == $root.cohort.metric and
      (.value | type == "number" and . > 0) and
      (.manifestId | digest) and
      (.normalizedManifestDigest | digest) and
      .manifestId == .normalizedManifestDigest and
      .normalizedManifestDigest == $root.comparator.mustEqual.manifestDigest and
      .scenarioProfile == "realistic-repeat" and
      .appCommit == $root.comparator.intentionalVariant.appCommit and
      (.appCommit | sha40) and
      .appExecutableDigest == $root.comparator.mustEqual.appExecutableDigest and
      .buildConfiguration == $root.comparator.mustEqual.buildConfiguration and
      (.device.idHash | digest) and
      .device.idHash == $root.comparator.mustEqual.deviceIdHash and
      .device.model == $root.comparator.mustEqual.deviceModel and
      .device.osVersion == $root.comparator.mustEqual.osVersion and
      .server.buildSha == $root.comparator.mustEqual.serverBuildSha and
      .server.fixtureVersion == $root.comparator.mustEqual.fixtureVersion and
      .server.metricsSchemaVersion == $root.comparator.mustEqual.metricsSchemaVersion and
      .network.profile == $root.comparator.mustEqual.networkProfile and
      (.network.interface | nonempty) and
      (.observedCovariate | keys | sort) == ([
        "batteryPercent", "endedAt", "networkInterface", "startedAt", "thermalState"
      ] | sort) and
      (.observedCovariate.batteryPercent | type == "number" and . >= 0 and . <= 100) and
      (.observedCovariate.thermalState | IN("nominal", "fair", "serious", "critical")) and
      (.observedCovariate.startedAt | nonempty) and
      (.observedCovariate.endedAt | nonempty) and
      .observedCovariate.networkInterface == .network.interface and
      .request.route == $root.comparator.mustEqual.primaryRoute and
      (if $requestObserved then
        (.request.responseRequestId | nonempty) and
        .request.responseRequestId == .request.metricsRequestId and
        .request.statusCode == 200 and
        .request.terminationReason == "finish" and
        (.request.serverResponseBytes | type == "number" and . > 0) and
        (.request.serverActualBodyBytesWritten | type == "number" and . > 0) and
        (.request.clientReceivedBodyBytes | type == "number" and . > 0)
      else
        .request.responseRequestId == null and
        .request.metricsRequestId == null and
        .request.statusCode == null and
        .request.terminationReason == "not-requested" and
        .request.serverResponseBytes == 0 and
        .request.serverActualBodyBytesWritten == 0 and
        .request.clientReceivedBodyBytes == 0 and
        (.cache.key | nonempty) and
        .cache.outcome == "fresh_hit"
      end) and
      .runDeleted == true
    )
  ' "$file" >/dev/null || fail "$expected_stage must be sealed physical-device 5/5 evidence with frozen provenance, correlation, lifecycle, and recomputed p50"
}

validate_decision() {
  local file="$1"
  jq -e '
    def sha40: type == "string" and test("^[0-9a-f]{40}$");
    def digest: type == "string" and test("^sha256:[0-9a-f]{64}$");
    def metricName: type == "string" and test("^[A-Za-z][A-Za-z0-9._-]{0,63}$");
    .stage == "decision" and
    .frozen == true and
    .measurementContractId == "performance-measurement-contract-v1" and
    (.target.metric | metricName) and
    (.target.direction == "lowerIsBetter" or .target.direction == "higherIsBetter") and
    (.target.improvementThresholdPercent | type) == "number" and
    (.target.noiseFloorPercent | type) == "number" and
    .target.improvementThresholdPercent > .target.noiseFloorPercent and
    (.comparator.mustEqual | keys) == ([
      "appExecutableDigest", "buildConfiguration", "deviceIdHash", "deviceModel", "fixtureVersion", "flowId",
      "manifestDigest", "metricsSchemaVersion", "networkProfile", "osVersion", "primaryRoute",
      "scenarioProfile", "serverBuildSha"
    ] | sort) and
    (.comparator.mustEqual.appExecutableDigest | digest) and
    (.comparator.mustEqual.deviceIdHash | digest) and
    (.comparator.mustEqual.serverBuildSha | sha40) and
    .comparator.mustEqual.fixtureVersion == "natural-measurement-v1" and
    .comparator.mustEqual.metricsSchemaVersion == 2 and
    (.comparator.mustEqual.manifestDigest | digest) and
    .comparator.mustEqual.buildConfiguration == "Release" and
    .comparator.mustEqual.scenarioProfile == "realistic-repeat" and
    .comparator.mustEqual.networkProfile == "natural" and
    ((.comparator.mustEqual.flowId | type) == "string" and (.comparator.mustEqual.flowId | length) > 0) and
    ((.comparator.mustEqual.primaryRoute | type) == "string" and (.comparator.mustEqual.primaryRoute | length) > 0) and
    (.comparator.seedOrder | type) == "array" and
    (.comparator.seedOrder | length) == 5 and
    all(.comparator.seedOrder[]; type == "string" and length > 0) and
    (.comparator.seedOrder | unique | length) == 5 and
    (.instruments.requirement == "required" or .instruments.requirement == "optional") and
    .allowedRegression == {
      "requestCountDeltaMax": .allowedRegression.requestCountDeltaMax,
      "errorCountMax": 0,
      "cacheSafetyRequired": true
    } and
    (.allowedRegression.requestCountDeltaMax | type) == "number" and
    .allowedRegression.requestCountDeltaMax >= 0
  ' "$file" >/dev/null || fail "decision must freeze the measurement-contract reference, target/noise threshold, exact comparator, seed order, regression budget, and trace rule"
}

case "$stage" in
  readiness)
    validate_readiness "$artifact"
    echo "PASS readiness: artifact=$artifact"
    ;;
  baseline|candidate)
    validate_cohort "$stage" "$artifact"
    echo "PASS $stage: sealed physical-device 5/5 provenance and raw p50 verified"
    ;;
  decision)
    validate_decision "$artifact"
    echo "PASS decision: frozen target, comparator, regression budget, and measurement-contract reference verified"
    ;;
  closeout)
    baseline="$artifact_dir/baseline.json"
    decision="$artifact_dir/decision.json"
    candidate="$artifact_dir/candidate.json"
    for required in "$baseline" "$decision" "$candidate"; do
      [[ -f "$required" ]] || fail "missing prerequisite artifact: $required (stage unfinished)"
      jq empty "$required" >/dev/null 2>&1 || fail "invalid prerequisite JSON: $required"
    done
    validate_cohort baseline "$baseline"
    validate_decision "$decision"
    validate_cohort candidate "$candidate"
    jq -e --slurpfile baseline "$baseline" --slurpfile decision "$decision" --slurpfile candidate "$candidate" '
      def digest: type == "string" and test("^sha256:[0-9a-f]{64}$");
      def delta($actual; $expected):
        (($actual - $expected) | if . < 0 then -. else . end) <= 0.000001;
      .stage == "closeout" and
      .sealed == true and
      $baseline[0].comparator.mustEqual == $candidate[0].comparator.mustEqual and
      $baseline[0].comparator.mustEqual == $decision[0].comparator.mustEqual and
      $baseline[0].cohort.seeds == $candidate[0].cohort.seeds and
      $baseline[0].cohort.seeds == $decision[0].comparator.seedOrder and
      $baseline[0].cohort.metric == $candidate[0].cohort.metric and
      $baseline[0].cohort.metric == $decision[0].target.metric and
      .comparison.metric == $decision[0].target.metric and
      (.comparison.improvementPercent | type) == "number" and
      .comparison.improvementPercent >= $decision[0].target.improvementThresholdPercent and
      $decision[0].target.improvementThresholdPercent > $decision[0].target.noiseFloorPercent and
      .comparison.baselineP50 == ($baseline[0].cohort.rawSamples | sort | .[2]) and
      .comparison.candidateP50 == ($candidate[0].cohort.rawSamples | sort | .[2]) and
      delta(.comparison.improvementPercent;
        if $decision[0].target.direction == "lowerIsBetter" then
          ((.comparison.baselineP50 - .comparison.candidateP50) / .comparison.baselineP50 * 100)
        else
          ((.comparison.candidateP50 - .comparison.baselineP50) / .comparison.baselineP50 * 100)
        end
      ) and
      .allowedRegressionObserved.requestCountDelta <= $decision[0].allowedRegression.requestCountDeltaMax and
      .allowedRegressionObserved.errorCount <= $decision[0].allowedRegression.errorCountMax and
      .cacheSafety.ttlFreshHit == true and
      .cacheSafety.driftShowsNewVersion == true and
      .cacheSafety.mutationInvalidates == true and
      .cacheSafety.userSwitchIsolated == true and
      .cacheSafety.staleExpirySeparated == true and
      .cacheSafety.regressionTestsPassed == true and
      .failedCohorts.baseline == $baseline[0].failedCohorts and
      .failedCohorts.candidate == $candidate[0].failedCohorts and
      .claims.simulatorEvidencePromoted == false and
      .claims.userResponseTimeMetric == false and
      .claims.p95PrimaryMetric == false and
      .claims.physicalDevicePerformanceClaim == true and
      (.claims.cacheToPixelClaim | type) == "boolean" and
      (if .claims.cacheToPixelClaim then
        .presentationEvidence.valid == true and
        .presentationEvidence.exportable == true and
        .presentationEvidence.correlated == true and
        (.presentationEvidence.checksum | digest)
      else
        (.presentationEvidence == null or .presentationEvidence.status == "not-captured")
      end) and
      (if $decision[0].instruments.requirement == "required" then
        .trace.valid == true and .trace.exportable == true and
        (.trace.checksum | digest)
      else
        (.claims.instrumentsClaim == null or .claims.instrumentsClaim == "")
      end)
    ' "$artifact" >/dev/null || fail "physical provenance, comparator, p50 target/noise floor, regression budget, failed-cohort preservation, cache safety, claim boundary, or trace rule mismatch"
    echo "PASS closeout: physical same-condition comparison, safety, and claim boundaries verified"
    ;;
esac
