#!/usr/bin/env bash

set -euo pipefail

usage() {
  cat >&2 <<'USAGE'
Usage: evaluate_two_surface_image_performance.sh \
  --artifact-dir <path> \
  (--publication-evidence-dir <external-path> | --legacy-public-only) \
  [--release-binary <path>] \
  [--expected-app-commit <40-char-sha>]
USAGE
}

fail() {
  echo "FAIL two-surface-image-performance: $*" >&2
  exit 1
}

artifact_dir=""
publication_evidence_dir=""
legacy_public_only=false
expected_app_commit=""
release_binary=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --artifact-dir) artifact_dir="${2:-}"; shift 2 ;;
    --publication-evidence-dir) publication_evidence_dir="${2:-}"; shift 2 ;;
    --legacy-public-only) legacy_public_only=true; shift ;;
    --release-binary) release_binary="${2:-}"; shift 2 ;;
    --expected-app-commit) expected_app_commit="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
  esac
done

[[ -n "$artifact_dir" ]] || { usage; exit 2; }
if [[ -n "$publication_evidence_dir" && "$legacy_public_only" == true ]]; then
  fail "choose either private publication evidence or legacy public-only validation"
fi
if [[ -z "$publication_evidence_dir" && "$legacy_public_only" == false ]]; then
  fail "new publication validation requires an external private aggregate directory"
fi
if [[ -n "$publication_evidence_dir" && -z "$release_binary" ]]; then
  fail "new publication validation requires the inspected Release executable"
fi
command -v jq >/dev/null || fail "jq is required"
command -v python3 >/dev/null || fail "python3 is required"
command -v shasum >/dev/null || fail "shasum is required"
[[ -d "$artifact_dir" ]] || fail "artifact directory not found: $artifact_dir"

script_dir="$(cd "$(dirname "$0")" && pwd -P)"
repo_root="$(cd "$script_dir/.." && pwd -P)"
if [[ -z "$expected_app_commit" ]]; then
  expected_app_commit="$(git -C "$repo_root" rev-parse HEAD)"
fi
[[ "$expected_app_commit" =~ ^[0-9a-f]{40}$ ]] \
  || fail "expected app commit must be a 40-character lowercase SHA"
publication_verifier="$script_dir/verify_published_image_performance.py"
path_validator="$script_dir/validate_private_output_path.py"
build_validator="$script_dir/validate_two_surface_image_performance_build.sh"

readme="$artifact_dir/README.md"
contract="$artifact_dir/contract.json"
trainer="$artifact_dir/trainer-home.json"
trainee="$artifact_dir/trainee-home.json"
closeout="$artifact_dir/closeout.json"

entry_count="$(find "$artifact_dir" -mindepth 1 -print | wc -l | tr -d '[:space:]')"
[[ "$entry_count" == "5" ]] || fail "public artifact directory must contain exactly the five allowed files"

for required in "$readme" "$contract" "$trainer" "$trainee" "$closeout"; do
  [[ -f "$required" && ! -L "$required" ]] || fail "missing or non-regular artifact: $required (experiment unfinished)"
done

python3 - "$contract" "$trainer" "$trainee" "$closeout" <<'PY' \
  || fail "artifact JSON must use finite standard JSON numbers"
import json
import sys


def reject_nonfinite(value):
    raise ValueError(f"non-finite JSON number: {value}")


for path in sys.argv[1:]:
    with open(path, encoding="utf-8") as artifact:
        json.load(artifact, parse_constant=reject_nonfinite)
PY

validate_privacy_boundary() {
  local file="$1"
  jq -e '
    def normalizedKey:
      ascii_downcase | gsub("[^a-z0-9]"; "");
    def forbiddenKey:
      normalizedKey | IN(
        "tracepath", "tracepathlocal", "servermetricspath", "servermetricspathlocal",
        "deviceid", "deviceidentifier", "deviceidentifierdigest", "udid", "localpath", "tailscaleaddress",
        "rawhttpbody", "rawlog", "rawlogs", "serverurl", "xctracedevice",
        "apppathlocal", "provenance", "provenanceprivate", "cohortprivate",
        "deviceserialnumber", "trace", "servermetrics", "rawservermetrics",
        "requestlog", "requestlogs"
      );
    def forbiddenValue:
      type == "string" and (
        test("(^|/)users/"; "i") or
        test("(^|/)home/"; "i") or
        test("(^|/)private/(tmp|var)(/|$)"; "i") or
        test("(^|/)tmp/"; "i") or
        test("(^|/)var/folders/"; "i") or
        test("(https?|file)://"; "i") or
        test("\\.trace(v3)?([^[:alnum:]]|$)"; "i") or
        test("(cohort-private|device-lock-state-private|provenance-private|server-metrics)\\.json"; "i") or
        test("(^|[^0-9])100\\.[0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3}([^0-9]|$)") or
        test("^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}$") or
        test("^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$")
      );
    ([.. | objects | keys[] | select(forbiddenKey)] | length) == 0 and
    ([.. | strings | select(forbiddenValue)] | length) == 0
  ' "$file" >/dev/null || fail "private raw evidence or identifying path leaked into public artifact: $file"
}

validate_readme_privacy_boundary() {
  if grep -E -i -q \
    '(/Users/|/home/|/private/(tmp|var)(/|$)|/tmp/|/var/folders/|https?://|file://|100\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}|[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}|cohort-private\.json|device-lock-state-private\.json|provenance-private\.json|server-metrics\.json|recording\.trace(v3)?)' \
    "$readme"; then
    fail "private raw evidence or identifying path leaked into public artifact: $readme"
  fi
}

validate_contract() {
  jq -e '
    .schemaVersion == 1 and
    .contractId == "two-surface-image-performance-v1" and
    .frozen == true and
    .claimBoundary == {
      "scenarioImagesTerminal": "terminal-state-proxy",
      "pixelReadyClaim": false,
      "screensMeasuredIndependently": true,
      "sourceAttestationScope": "same-profile-executable-physical-comparison",
      "legacyRebuildFromBaseHeadOrFinalCommitClaim": false
    } and
    .build == {
      "configuration": "Profile",
      "sameExecutableRequired": true,
      "runtimeVariantCompilationCondition": "TNT_PERFORMANCE_VARIANTS",
      "runtimeVariantExcludedFromDebugAndRelease": true,
      "releaseBinaryMustExcludeVariantAndResetSymbols": true
    } and
    .publication == {
      "privateAggregateVerificationRequiredForNewPublication": true,
      "externalEvidenceDirectoryRequired": true,
      "legacyPublicOnlyModeAllowed": true,
      "legacyVerificationState": "unavailable-for-legacy-artifact",
      "externalVerificationState": "verified-external-private-aggregates",
      "externalSourceAttestation": {
        "attestationKind": "clean-head-profile-executable",
        "cleanWorktreeVerified": true,
        "finalCommitEquivalent": true,
        "rebuildFromBaseHeadOrFinalCommitVerified": true
      }
    } and
    .screens == {
      "trainer-home": {
        "baselineVariant": "historical-baseline",
        "candidateVariant": "existing-candidate",
        "legacyAttestationKind": "legacy-executable-only",
        "expectedImageCount": 6,
        "baselineResponsivenessVariants": [
          "historical-baseline", "existing-candidate"
        ],
        "confirmationResponsivenessVariants": [
          "historical-baseline", "existing-candidate"
        ],
        "baselineResponsivenessOrder": ["ABBA", "BAAB", "ABBA"],
        "memoryLabelVariants": {
          "A": "historical-baseline",
          "B": "existing-candidate"
        }
      },
      "trainee-home": {
        "baselineVariant": "current-baseline",
        "candidateVariant": "new-candidate",
        "legacyAttestationKind": "legacy-patch-digest-unreproducible",
        "expectedImageCount": 3,
        "baselineResponsivenessVariants": ["current-baseline"],
        "confirmationResponsivenessVariants": [
          "current-baseline", "new-candidate"
        ],
        "baselineResponsivenessOrder": ["AAAA", "A"],
        "memoryLabelVariants": {
          "C": "current-baseline",
          "D": "new-candidate"
        }
      }
    } and
    .world == {
      "trainerCount": 1,
      "traineeCount": 6,
      "dietsPerTraineePerDay": 3,
      "workoutsPerTraineePerDay": 1,
      "weeklySchedulesPerTrainee": 1,
      "sharedManifestRequired": true
    } and
    .sampling == {
      "baselineValidSamplesPerFamilyAndCacheState": {
        "trainer-home": 6,
        "trainee-home": 5
      },
      "confirmationOrder": ["ABBA", "BAAB", "ABBA"],
      "confirmationSamplesPerVariant": 6,
      "memorySeriesCountPerVariant": 5,
      "memoryReentriesPerSeries": 6,
      "memoryConfirmationOrder": ["ABBA", "BAAB", "AB"],
      "primaryResponsivenessMetrics": [
        "scenario_images_terminal_ms",
        "origin_request_count"
      ]
    } and
    .thresholds == {
      "hitchGoodMsPerSecond": 10,
      "warmTerminalGateMs": 500,
      "primaryMetricImprovementPercent": 20,
      "terminalAbsoluteImprovementMs": 100,
      "hitchImprovementPercent": 30,
      "requestOrDuplicateReductionPercent": 80,
      "imageProcessingCpuReductionPercent": 30,
      "peakMemoryIncreaseAbsoluteMiB": 10,
      "peakMemoryIncreasePercent": 15
    } and
    .noise == {
      "time": "baseline-five-percent",
      "count": "zero",
      "memory": "max-control-median-plus-three-mad-or-three-mib",
      "latencyInconclusive": "max-1.4826-mad-greater-than-effect"
    } and
    .verdicts == [
      "adopt", "reject-no-problem", "reject-no-improvement", "reject-guardrail", "inconclusive"
    ] and
    .invalidSamplesPreserved == true and
    .publicEvidence == "aggregate-only-user-review-required" and
    .sourceAttestationRequiredFields == [
      "attestationKind", "cleanWorktreeVerified", "finalCommitEquivalent"
    ] and
    .privateEvidence == [
      "device-identifiers", "local-paths", "raw-http", "raw-logs", "tailscale-details", "traces"
    ]
  ' "$contract" >/dev/null || fail "frozen experiment contract mismatch"
}

validate_metric() {
  local screen_file="$1"
  jq -e '
    def nonnegative: type == "number" and . >= 0;
    def approximatelyEqual($expected):
      ((. - $expected) | fabs) <= 0.000000001;
    def metricName:
      IN(
        "scenario_images_terminal_ms",
        "origin_request_count"
      );
    def lowerBy($percent):
      .candidateP50 <= (.baselineP50 * (1 - ($percent / 100)));
    def maxWithinNoise:
      .candidateMax <= (.baselineMax + .noiseBudget);
    def expectedAcceptance:
      if .name == "scenario_images_terminal_ms" then "relative-20-and-absolute-100"
      elif .name == "origin_request_count" then "eliminate-or-80-percent"
      else null end;
    def expectedNoiseBudget:
      if .name == "scenario_images_terminal_ms" then .baselineP50 * 0.05
      else 0 end;
    (.name | metricName) and
    .acceptance == expectedAcceptance and
    (.baselineP50 | nonnegative) and (.candidateP50 | nonnegative) and
    (.baselineMax | nonnegative) and (.candidateMax | nonnegative) and
    (.noiseBudget | nonnegative) and
    (expectedNoiseBudget as $expectedNoiseBudget |
      (.noiseBudget | approximatelyEqual($expectedNoiseBudget))) and
    maxWithinNoise and
     (if .acceptance == "relative-20-and-absolute-100" then
       lowerBy(20) and ((.baselineP50 - .candidateP50) >= 100)
     elif .acceptance == "eliminate-or-80-percent" then
       (.candidateP50 == 0 or lowerBy(80)) and .candidateMax <= .baselineMax
     else false end)
  ' <<<"$2" >/dev/null || fail "adopted metric does not satisfy its frozen threshold: $screen_file"
}

validate_memory_guardrails() {
  local file="$1"
  local absolute_mib percent
  absolute_mib="$(jq -r '.thresholds.peakMemoryIncreaseAbsoluteMiB' "$contract")"
  percent="$(jq -r '.thresholds.peakMemoryIncreasePercent' "$contract")"

  jq -e \
    --argjson absoluteBytes "$((absolute_mib * 1024 * 1024))" \
    --argjson percent "$percent" '
    def isNumber: type == "number";
    def isBoolean: type == "boolean";
    if .candidate == null then
      true
    else
      .candidate.guardrails.cumulativePeakMedianBytes as $memory |
      .candidate.guardrails.idleAccumulation as $accumulation |
      ($memory.baseline | isNumber and . >= 0) and
      ($memory.candidate | isNumber and . >= 0) and
      ($memory.delta | isNumber) and
      ($memory.budget | isNumber and . > 0) and
      ($memory.delta == ($memory.candidate - $memory.baseline)) and
      ($memory.budget == ([$absoluteBytes, ($memory.baseline * $percent / 100)] | max)) and
      (.candidate.guardrails.peakMemoryPassed | isBoolean) and
      (.candidate.guardrails.peakMemoryPassed == ($memory.delta < $memory.budget)) and
      ($accumulation.baselineGrowthMedianBytes | isNumber) and
      ($accumulation.baselineGrowthMadBytes | isNumber and . >= 0) and
      ($accumulation.candidateGrowthMedianBytes | isNumber) and
      ($accumulation.noiseBudgetBytes | isNumber and . > 0) and
      ($accumulation.baselineSlopeMedianBytesPerReentry | isNumber) and
      ($accumulation.candidateSlopeMedianBytesPerReentry | isNumber) and
      ($accumulation.slopeBudgetBytesPerReentry | isNumber and . > 0) and
      (
        $accumulation.noiseBudgetBytes ==
        ([
          ($accumulation.baselineGrowthMedianBytes + 3 * $accumulation.baselineGrowthMadBytes),
          (3 * 1024 * 1024)
        ] | max)
      ) and
      (
        $accumulation.slopeBudgetBytesPerReentry ==
        ($accumulation.noiseBudgetBytes / 6)
      ) and
      (.candidate.guardrails.memoryAccumulationPassed | isBoolean) and
      (
        .candidate.guardrails.memoryAccumulationPassed ==
        (
          $accumulation.candidateGrowthMedianBytes <= $accumulation.noiseBudgetBytes and
          $accumulation.candidateSlopeMedianBytesPerReentry <= $accumulation.slopeBudgetBytesPerReentry
        )
      ) and
      (.candidate.guardrails.imageIdentityPassed | isBoolean) and
      (.candidate.guardrails.safetyRegressionPassed | isBoolean) and
      (.candidate.guardrails.latencyDispersionPassed | isBoolean) and
      (
        .candidate.guardrailsPassed ==
        (
          .candidate.guardrails.peakMemoryPassed and
          .candidate.guardrails.memoryAccumulationPassed and
          .candidate.guardrails.imageIdentityPassed and
          .candidate.guardrails.safetyRegressionPassed and
          .candidate.guardrails.latencyDispersionPassed
        )
      )
    end
  ' "$file" >/dev/null || fail "memory guardrail evidence is missing, contradictory, or outside the frozen budget: $file"
}

validate_screen() {
  local file="$1"
  local expected_screen="$2"
  local expected_count expected_baseline_variant expected_candidate_variant
  local expected_baseline_samples confirmation_samples memory_samples
  local memory_series_length confirmation_order primary_metrics
  local publication_mode legacy_attestation_kind external_attestation_kind
  expected_count="$(jq -r --arg screen "$expected_screen" '.screens[$screen].expectedImageCount' "$contract")"
  expected_baseline_variant="$(jq -r --arg screen "$expected_screen" '.screens[$screen].baselineVariant' "$contract")"
  expected_candidate_variant="$(jq -r --arg screen "$expected_screen" '.screens[$screen].candidateVariant' "$contract")"
  expected_baseline_samples="$(jq -r --arg screen "$expected_screen" '.sampling.baselineValidSamplesPerFamilyAndCacheState[$screen]' "$contract")"
  confirmation_samples="$(jq -r '.sampling.confirmationSamplesPerVariant' "$contract")"
  memory_samples="$(jq -r '.sampling.memorySeriesCountPerVariant' "$contract")"
  memory_series_length="$(jq -r '.sampling.memoryReentriesPerSeries' "$contract")"
  confirmation_order="$(jq -c '.sampling.confirmationOrder' "$contract")"
  primary_metrics="$(jq -c '.sampling.primaryResponsivenessMetrics' "$contract")"
  publication_mode="external"
  [[ "$legacy_public_only" == true ]] && publication_mode="legacy"
  legacy_attestation_kind="$(jq -r --arg screen "$expected_screen" '.screens[$screen].legacyAttestationKind' "$contract")"
  external_attestation_kind="$(jq -r '.publication.externalSourceAttestation.attestationKind' "$contract")"

  jq -e \
    --arg screen "$expected_screen" \
    --argjson count "$expected_count" \
    --argjson baselineSamples "$expected_baseline_samples" \
    --argjson confirmationSamples "$confirmation_samples" \
    --argjson memorySamples "$memory_samples" \
    --argjson memorySeriesLength "$memory_series_length" \
    --argjson confirmationOrder "$confirmation_order" \
    --argjson primaryMetrics "$primary_metrics" \
    --arg baselineVariant "$expected_baseline_variant" \
    --arg candidateVariant "$expected_candidate_variant" \
    --arg publicationMode "$publication_mode" \
    --arg expectedAppCommit "$expected_app_commit" \
    --arg legacyAttestationKind "$legacy_attestation_kind" \
    --arg externalAttestationKind "$external_attestation_kind" '
    def sha40: type == "string" and test("^[0-9a-f]{40}$");
    def digest: type == "string" and test("^sha256:[0-9a-f]{64}$");
    def nonempty: type == "string" and length > 0;
    def allowedKeys($allowed):
      type == "object" and ((keys - $allowed) | length) == 0;
    def validVerdict: IN("adopt", "reject-no-problem", "reject-no-improvement", "reject-guardrail", "inconclusive");
    def validDisposition: IN("unchanged", "retained", "reverted", "separate-decision-required");
    def nonnegative: type == "number" and . >= 0;
    def approximatelyEqual($expected):
      ((. - $expected) | fabs) <= 0.000000001;
    def metricWellFormed:
      (. | allowedKeys([
        "name", "acceptance", "baselineP50", "candidateP50",
        "baselineMax", "candidateMax", "noiseBudget"
      ])) and
      (.baselineP50 | nonnegative) and
      (.candidateP50 | nonnegative) and
      (.baselineMax | nonnegative) and
      (.candidateMax | nonnegative) and
      (.noiseBudget | nonnegative) and
      (if .name == "scenario_images_terminal_ms" then
         .acceptance == "relative-20-and-absolute-100" and
         ((.baselineP50 * 0.05) as $expectedNoise |
           (.noiseBudget | approximatelyEqual($expectedNoise)))
       elif .name == "origin_request_count" then
         .acceptance == "eliminate-or-80-percent" and
         .noiseBudget == 0
       else false end);
    def metricPasses:
      metricWellFormed and
      (if .name == "scenario_images_terminal_ms" then
         .candidateP50 <= (.baselineP50 * 0.8) and
         (.baselineP50 - .candidateP50) >= 100 and
         .candidateMax <= (.baselineMax + .noiseBudget)
       elif .name == "origin_request_count" then
         (.candidateP50 == 0 or .candidateP50 <= (.baselineP50 * 0.2)) and
         .candidateMax <= .baselineMax
       else false end);
    def measuredAcceptance:
      (.candidate.primaryMetrics | type) == "array" and
      [.candidate.primaryMetrics[].name] == $primaryMetrics and
      all(.candidate.primaryMetrics[]; metricPasses);
    (. | allowedKeys([
      "schemaVersion", "screen", "evidenceClass", "sealed", "verdict",
      "codeDisposition", "expectedImageCount", "source", "baseline",
      "candidate", "gates", "stopConditionEvidence",
      "noUnapprovedProductDiff", "performanceClaimPublished",
      "inconclusiveReason"
    ])) and
    (.source | allowedKeys(
      if $publicationMode == "legacy" then
        if $screen == "trainer-home" then [
          "appCommit", "serverBuild", "fixtureManifest",
          "profileExecutableDigest", "buildConfiguration", "deviceModel",
          "osVersion", "attestationKind", "attestationScope",
          "cleanWorktreeVerified", "finalCommitEquivalent",
          "rebuildFromBaseHeadOrFinalCommitVerified",
          "sourceAttestationLimitation", "patchDigestAvailable"
        ] else [
          "appCommit", "serverBuild", "fixtureManifest",
          "profileExecutableDigest", "buildConfiguration", "deviceModel",
          "osVersion", "attestationKind", "attestationScope",
          "cleanWorktreeVerified", "finalCommitEquivalent",
          "rebuildFromBaseHeadOrFinalCommitVerified",
          "sourceAttestationLimitation", "sourceTreePatchDigest",
          "patchDigestRecomputable"
        ] end
      else [
        "appCommit", "serverBuild", "fixtureManifest",
        "profileExecutableDigest", "buildConfiguration", "deviceModel",
        "osVersion", "attestationKind", "attestationScope",
        "cleanWorktreeVerified", "finalCommitEquivalent",
        "rebuildFromBaseHeadOrFinalCommitVerified"
      ] end
    )) and
    (.baseline | allowedKeys(
      if $publicationMode == "legacy" then
        ["variant", "screening", "invalidSamples"]
      else
        ["variant", "screening"]
      end
    )) and
    (.baseline.screening | allowedKeys([
      "responsivenessColdValid", "responsivenessWarmValid",
      "networkColdValid", "networkWarmValid", "memorySeriesValid",
      "memorySeriesLength"
    ])) and
    (if $publicationMode == "legacy" then
       all(
         .baseline.invalidSamples[];
         (. | allowedKeys(["valid", "reason", "count"]))
       )
     else
       (.baseline | has("invalidSamples") | not)
     end) and
    (.gates | allowedKeys(["userVisible", "resourceRisk"])) and
    all(
      [.gates.userVisible, .gates.resourceRisk][];
      (. | allowedKeys(["open", "reasons"]))
    ) and
    (if .candidate == null then true else
       (.candidate | allowedKeys(
         [
           "variant", "confirmationOrder", "samplesPerVariant",
           "sameProfileExecutable", "acceptancePassed", "guardrailsPassed",
           "screening", "primaryMetrics", "guardrails"
         ] + (
           if $publicationMode == "legacy" then ["invalidSamples"] else [] end
         )
       )) and
       (.candidate.screening | allowedKeys([
         "responsivenessColdValid", "responsivenessWarmValid",
         "networkColdValid", "networkWarmValid", "memorySeriesValid",
         "memorySeriesLength"
       ])) and
       all(
         .candidate.primaryMetrics[];
         metricWellFormed
       ) and
       (.candidate.guardrails | allowedKeys([
         "peakMemoryPassed", "memoryAccumulationPassed",
         "imageIdentityPassed", "safetyRegressionPassed",
         "latencyDispersionPassed", "cumulativePeakMedianBytes",
         "idleAccumulation"
       ])) and
       (.candidate.guardrails.cumulativePeakMedianBytes | allowedKeys([
         "baseline", "candidate", "delta", "budget"
       ])) and
       (.candidate.guardrails.idleAccumulation | allowedKeys([
         "baselineGrowthMedianBytes", "baselineGrowthMadBytes",
         "candidateGrowthMedianBytes", "noiseBudgetBytes",
         "baselineSlopeMedianBytesPerReentry",
         "candidateSlopeMedianBytesPerReentry",
         "slopeBudgetBytesPerReentry"
       ])) and
       (if $publicationMode == "legacy" then
          all(
            .candidate.invalidSamples[];
            (. | allowedKeys(["valid", "reason", "count"]))
          )
        else
          (.candidate | has("invalidSamples") | not)
        end) and
       (.candidate.acceptancePassed == measuredAcceptance)
     end) and
    .schemaVersion == 1 and
    .screen == $screen and
    .evidenceClass == "physical-device" and
    .sealed == true and
    (.verdict | validVerdict) and
    (.codeDisposition | validDisposition) and
    .expectedImageCount == $count and
    (.source.appCommit | sha40) and
    (.source.serverBuild | sha40) and
    (.source.fixtureManifest | digest) and
    (.source.profileExecutableDigest | digest) and
    .source.buildConfiguration == "Profile" and
    (.source.deviceModel | nonempty) and
    (.source.osVersion | nonempty) and
    .source.attestationScope == "same-profile-executable-physical-comparison" and
    (if $publicationMode == "legacy" then
       .source.cleanWorktreeVerified == false and
       .source.finalCommitEquivalent == false and
       .source.rebuildFromBaseHeadOrFinalCommitVerified == false and
       (.source.sourceAttestationLimitation | nonempty) and
       .source.attestationKind == $legacyAttestationKind and
       (if $screen == "trainer-home" then
          .source.patchDigestAvailable == false
        else
          (.source.sourceTreePatchDigest | digest) and
          .source.patchDigestRecomputable == false
        end)
     else
       .source.attestationKind == $externalAttestationKind and
       .source.appCommit == $expectedAppCommit and
       .source.cleanWorktreeVerified == true and
       .source.finalCommitEquivalent == true and
       .source.rebuildFromBaseHeadOrFinalCommitVerified == true and
       (.source | has("sourceAttestationLimitation") | not) and
       (.source | has("patchDigestAvailable") | not) and
       (.source | has("sourceTreePatchDigest") | not) and
       (.source | has("patchDigestRecomputable") | not)
     end) and
    .baseline.screening.responsivenessColdValid == $baselineSamples and
    .baseline.screening.responsivenessWarmValid == $baselineSamples and
    .baseline.screening.networkColdValid == $baselineSamples and
    .baseline.screening.networkWarmValid == $baselineSamples and
    .baseline.variant == $baselineVariant and
    .baseline.screening.responsivenessColdValid == .baseline.screening.responsivenessWarmValid and
    .baseline.screening.responsivenessColdValid == .baseline.screening.networkColdValid and
    .baseline.screening.responsivenessColdValid == .baseline.screening.networkWarmValid and
    .baseline.screening.memorySeriesValid == $memorySamples and
    .baseline.screening.memorySeriesLength == $memorySeriesLength and
    (if $publicationMode == "legacy" then
       (.baseline.invalidSamples | type) == "array" and
       all(.baseline.invalidSamples[]; .valid == false and (.reason | nonempty))
     else true end) and
    (.gates.userVisible.open | type) == "boolean" and
    (.gates.resourceRisk.open | type) == "boolean" and
    (if .gates.userVisible.open then (.gates.userVisible.reasons | length) > 0 else true end) and
    (if .gates.resourceRisk.open then (.gates.resourceRisk.reasons | length) > 0 else true end) and
    (.stopConditionEvidence | nonempty) and
    .noUnapprovedProductDiff == true and
    (if .candidate == null then true else
       .candidate.variant == $candidateVariant and
       .candidate.confirmationOrder == $confirmationOrder and
       .candidate.samplesPerVariant == $confirmationSamples and
       .candidate.sameProfileExecutable == true and
       .candidate.screening.responsivenessColdValid == $confirmationSamples and
       .candidate.screening.responsivenessWarmValid == $confirmationSamples and
       .candidate.screening.networkColdValid == $confirmationSamples and
       .candidate.screening.networkWarmValid == $confirmationSamples and
       .candidate.screening.responsivenessColdValid == .candidate.samplesPerVariant and
       .candidate.screening.responsivenessWarmValid == .candidate.samplesPerVariant and
       .candidate.screening.networkColdValid == .candidate.samplesPerVariant and
       .candidate.screening.networkWarmValid == .candidate.samplesPerVariant and
       .candidate.screening.memorySeriesValid == $memorySamples and
       .candidate.screening.memorySeriesLength == $memorySeriesLength and
       (.candidate.primaryMetrics | type) == "array" and
       [.candidate.primaryMetrics[].name] == $primaryMetrics and
       (.candidate.guardrailsPassed | type) == "boolean" and
       (if $publicationMode == "legacy" then
          (.candidate.invalidSamples | type) == "array" and
          all(
            .candidate.invalidSamples[];
            .valid == false and
            (.reason | nonempty) and
            (
              if has("count") then
                .count as $count |
                if ($count | type) == "number" then
                  $count > 0 and ($count | floor) == $count
                else
                  false
                end
              else
                true
              end
            )
          )
        else true end)
     end) and
    (if .verdict == "adopt" then
       (.gates.userVisible.open or .gates.resourceRisk.open) and
       (.candidate | type) == "object" and
       .candidate.acceptancePassed == true and
       .candidate.guardrailsPassed == true and
       .candidate.guardrails.peakMemoryPassed == true and
       .candidate.guardrails.memoryAccumulationPassed == true and
       .candidate.guardrails.imageIdentityPassed == true and
       .candidate.guardrails.safetyRegressionPassed == true and
       .candidate.guardrails.latencyDispersionPassed == true
     elif .verdict == "reject-no-problem" then
       (.gates.userVisible.open | not) and (.gates.resourceRisk.open | not) and
       .candidate == null
     elif .verdict == "reject-no-improvement" then
       (.gates.userVisible.open or .gates.resourceRisk.open) and
       (.candidate | type) == "object" and .candidate.acceptancePassed == false
     elif .verdict == "reject-guardrail" then
       (.candidate | type) == "object" and .candidate.guardrailsPassed == false
     elif .verdict == "inconclusive" then
       (.inconclusiveReason | nonempty) and .performanceClaimPublished == false
     else false end)
  ' "$file" >/dev/null || fail "invalid or incomplete physical-device verdict: $expected_screen"

  validate_memory_guardrails "$file"

  if [[ "$(jq -r '.verdict' "$file")" == "adopt" ]]; then
    while IFS= read -r metric; do
      validate_metric "$file" "$metric"
    done < <(jq -c '.candidate.primaryMetrics[]' "$file")
  fi
}

validate_closeout() {
  local verification_state="verified-external-private-aggregates"
  [[ "$legacy_public_only" == true ]] \
    && verification_state="unavailable-for-legacy-artifact"
  jq -e \
    --arg verificationState "$verification_state" \
    --slurpfile trainer "$trainer" \
    --slurpfile trainee "$trainee" '
    def nonempty: type == "string" and length > 0;
    def digest: type == "string" and test("^sha256:[0-9a-f]{64}$");
    def allowedKeys($allowed):
      type == "object" and ((keys - $allowed) | length) == 0;
    def nonnegativeInteger:
      type == "number" and . >= 0 and (. | floor) == .;
    def positiveInteger:
      nonnegativeInteger and . > 0;
    def testResult($supportsSkipped):
      (. | allowedKeys(
        if $supportsSkipped then
          ["executed", "skipped", "failures"]
        else
          ["executed", "failures"]
        end
      )) and
      (.executed | positiveInteger) and
      (.failures | nonnegativeInteger) and
      (if $supportsSkipped then (.skipped | nonnegativeInteger) else true end);
    def detailedSafety:
      (.safetyRegression | keys | sort) == ([
        "allRequiredTestsPassed", "dataProfileTests", "dataTests",
        "hostRunnerTests", "presentationProfileTests", "presentationTests"
      ] | sort) and
      (.safetyRegression.presentationTests | testResult(true)) and
      (.safetyRegression.presentationProfileTests | testResult(true)) and
      (.safetyRegression.hostRunnerTests | testResult(false)) and
      (.safetyRegression.dataTests | testResult(true)) and
      (.safetyRegression.dataProfileTests | testResult(true)) and
      .safetyRegression.allRequiredTestsPassed == (
        [
          .safetyRegression.presentationTests.failures,
          .safetyRegression.presentationProfileTests.failures,
          .safetyRegression.hostRunnerTests.failures,
          .safetyRegression.dataTests.failures,
          .safetyRegression.dataProfileTests.failures
        ] | all(.[]; . == 0)
      );
    def expectedAggregateFiles: [
      "trainer-responsiveness-baseline.json",
      "trainer-responsiveness-confirmation.json",
      "trainer-memory.json",
      "trainee-responsiveness-baseline.json",
      "trainee-responsiveness-confirmation.json",
      "trainee-memory.json"
    ];
    (. | allowedKeys([
      "schemaVersion", "sealed", "contractId", "screenVerdicts",
      "claimScope", "automatedValidation", "releaseCleanliness",
      "safetyRegression", "privacyAudit", "publicationIntegrity",
      "productDiffAudit", "completionEvidence"
    ])) and
    (.claimScope | allowedKeys(
      if $verificationState == "unavailable-for-legacy-artifact" then
        [
          "performanceComparison", "rebuildFromBaseHeadOrFinalCommit",
          "sourceAttestationLimitation"
        ]
      else [
        "performanceComparison", "rebuildFromBaseHeadOrFinalCommit"
      ] end
    )) and
    (.automatedValidation | allowedKeys([
      "evaluatorRegressionTests", "commands"
    ])) and
    all(
      .automatedValidation.commands[];
      (. | allowedKeys(["command", "status"]))
    ) and
    (.releaseCleanliness | allowedKeys([
      "debugHasPerformanceVariantCondition",
      "releaseHasPerformanceVariantCondition",
      "releaseBinaryHasVariantArgument", "releaseBinaryHasResetSymbol",
      "releaseExecutableDigest"
    ])) and
    (.safetyRegression | allowedKeys([
      "allRequiredTestsPassed", "dataProfileTests", "dataTests",
      "hostRunnerTests", "presentationProfileTests", "presentationTests"
    ])) and
    (.privacyAudit | allowedKeys([
      "aggregateOnly", "rawEvidenceOutsideTrackedPublicPaths",
      "userApprovedPublicNumbers"
    ])) and
    (.productDiffAudit | allowedKeys(["noUnapprovedCandidateDiff"])) and
    .schemaVersion == 1 and
    .sealed == true and
    .contractId == "two-surface-image-performance-v1" and
    .screenVerdicts == {
      "trainer-home": $trainer[0].verdict,
      "trainee-home": $trainee[0].verdict
    } and
    .claimScope.performanceComparison == "same-profile-executable physical comparison" and
    (if $verificationState == "unavailable-for-legacy-artifact" then
       .claimScope.rebuildFromBaseHeadOrFinalCommit == false and
       (.claimScope.sourceAttestationLimitation | nonempty)
     else
       .claimScope.rebuildFromBaseHeadOrFinalCommit == true and
       (.claimScope | has("sourceAttestationLimitation") | not)
     end) and
    .automatedValidation.evaluatorRegressionTests == "pass" and
    (.automatedValidation.commands | type) == "array" and
    (.automatedValidation.commands | length) > 0 and
    all(.automatedValidation.commands[]; (.command | nonempty) and .status == "pass") and
    .releaseCleanliness.debugHasPerformanceVariantCondition == false and
    .releaseCleanliness.releaseHasPerformanceVariantCondition == false and
    .releaseCleanliness.releaseBinaryHasVariantArgument == false and
    .releaseCleanliness.releaseBinaryHasResetSymbol == false and
    (if $verificationState == "unavailable-for-legacy-artifact" then
       (
         (
           (.releaseCleanliness | keys | sort) == ([
             "debugHasPerformanceVariantCondition",
             "releaseHasPerformanceVariantCondition",
             "releaseBinaryHasVariantArgument",
             "releaseBinaryHasResetSymbol"
           ] | sort)
         ) or (
           (.releaseCleanliness | keys | sort) == ([
             "debugHasPerformanceVariantCondition",
             "releaseHasPerformanceVariantCondition",
             "releaseBinaryHasVariantArgument",
             "releaseBinaryHasResetSymbol",
             "releaseExecutableDigest"
           ] | sort) and
           (.releaseCleanliness.releaseExecutableDigest | digest)
         )
       ) and
       (
         (
           (.safetyRegression | keys) == ["allRequiredTestsPassed"] and
           .safetyRegression.allRequiredTestsPassed == true
         ) or detailedSafety
       )
     else
       (.releaseCleanliness | keys | sort) == ([
         "debugHasPerformanceVariantCondition",
         "releaseHasPerformanceVariantCondition",
         "releaseBinaryHasVariantArgument",
         "releaseBinaryHasResetSymbol",
         "releaseExecutableDigest"
       ] | sort) and
       (.releaseCleanliness.releaseExecutableDigest | digest) and
       detailedSafety
     end) and
    .privacyAudit.aggregateOnly == true and
    .privacyAudit.rawEvidenceOutsideTrackedPublicPaths == true and
    .privacyAudit.userApprovedPublicNumbers == true and
    .publicationIntegrity.privateAggregateVerification == $verificationState and
    .publicationIntegrity.requiredForNewPublication == true and
    (
      if $verificationState == "unavailable-for-legacy-artifact" then
        (.publicationIntegrity | keys) == [
          "privateAggregateVerification",
          "requiredForNewPublication"
        ]
      else
        (.publicationIntegrity | keys) == [
          "aggregateDigests",
          "privateAggregateVerification",
          "requiredForNewPublication"
        ] and
        (.publicationIntegrity.aggregateDigests | keys | sort) ==
          (expectedAggregateFiles | sort) and
        all(.publicationIntegrity.aggregateDigests[]; digest)
      end
    ) and
    .productDiffAudit.noUnapprovedCandidateDiff == true and
    (.completionEvidence | nonempty)
  ' "$closeout" >/dev/null || fail "closeout audit is incomplete or inconsistent"
}

validate_release_binary() {
  [[ -f "$release_binary" && ! -L "$release_binary" ]] \
    || fail "Release executable not found or is not a regular file: $release_binary"
  "$build_validator" --release-binary "$release_binary" >/dev/null \
    || fail "Release executable contains Profile-only measurement code"

  local expected_digest actual_digest
  expected_digest="$(jq -r '.releaseCleanliness.releaseExecutableDigest' "$closeout")"
  actual_digest="sha256:$(shasum -a 256 "$release_binary" | awk '{print $1}')"
  [[ "$expected_digest" == "$actual_digest" ]] \
    || fail "Release executable digest does not match closeout evidence"
}

validate_publication_evidence() {
  local evidence_dir="$1"
  set +e
  evidence_dir="$(python3 "$path_validator" --repository "$repo_root" --output "$evidence_dir")"
  local path_rc=$?
  set -e
  [[ $path_rc -eq 0 ]] || fail "publication evidence directory must be outside the repository"
  [[ -d "$evidence_dir" ]] || fail "publication evidence directory not found: $evidence_dir"

  local expected_files=(
    trainer-responsiveness-baseline.json
    trainer-responsiveness-confirmation.json
    trainer-memory.json
    trainee-responsiveness-baseline.json
    trainee-responsiveness-confirmation.json
    trainee-memory.json
  )
  local entry_count
  entry_count="$(find "$evidence_dir" -mindepth 1 -maxdepth 1 -print | wc -l | tr -d '[:space:]')"
  [[ "$entry_count" == "${#expected_files[@]}" ]] \
    || fail "publication evidence directory must contain exactly six aggregate files"

  local filename expected_digest actual_digest
  local evidence_paths=()
  for filename in "${expected_files[@]}"; do
    [[ -f "$evidence_dir/$filename" && ! -L "$evidence_dir/$filename" ]] \
      || fail "missing or non-regular publication aggregate: $filename"
    expected_digest="$(jq -r \
      --arg filename "$filename" \
      '.publicationIntegrity.aggregateDigests[$filename] // empty' \
      "$closeout")"
    actual_digest="sha256:$(shasum -a 256 "$evidence_dir/$filename" | awk '{print $1}')"
    [[ "$expected_digest" == "$actual_digest" ]] \
      || fail "publication aggregate digest mismatch: $filename"
    evidence_paths+=("$evidence_dir/$filename")
  done

  python3 - "${evidence_paths[@]}" <<'PY' \
    || fail "publication aggregates must share one physical-device source identity"
import json
import sys

device_identities = []
for path in sys.argv[1:]:
    with open(path, encoding="utf-8") as aggregate_file:
        aggregate = json.load(aggregate_file)
    identity = aggregate.get("source_identity")
    if not isinstance(identity, dict):
        raise SystemExit(1)
    device_identities.append(
        tuple(
            identity.get(field)
            for field in (
                "deviceModel",
                "osVersion",
                "deviceIdentifierDigest",
            )
        )
    )

if (
    any(not all(identity) for identity in device_identities)
    or any(
        identity != device_identities[0]
        for identity in device_identities[1:]
    )
):
    raise SystemExit(1)
PY

  local screen public_file
  for screen in trainer trainee; do
    public_file="$trainer"
    [[ "$screen" == "trainee" ]] && public_file="$trainee"
    python3 "$publication_verifier" \
      --baseline-responsiveness-aggregate "$evidence_dir/$screen-responsiveness-baseline.json" \
      --candidate-responsiveness-aggregate "$evidence_dir/$screen-responsiveness-confirmation.json" \
      --memory-aggregate "$evidence_dir/$screen-memory.json" \
      --public-result "$public_file" \
      --contract "$contract" \
      --expected-app-commit "$expected_app_commit" >/dev/null \
      || fail "private aggregate publication verification failed: $screen"
  done
}

for artifact in "$contract" "$trainer" "$trainee" "$closeout"; do
  validate_privacy_boundary "$artifact"
done
validate_readme_privacy_boundary

validate_contract
validate_screen "$trainer" "trainer-home"
validate_screen "$trainee" "trainee-home"
validate_closeout
if [[ -n "$publication_evidence_dir" ]]; then
  validate_release_binary
  validate_publication_evidence "$publication_evidence_dir"
fi

echo "PASS two-surface-image-performance: trainer=$(jq -r '.verdict' "$trainer") trainee=$(jq -r '.verdict' "$trainee")"
