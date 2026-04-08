#!/usr/bin/env bash

set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
validator="$script_dir/evaluate_two_surface_image_performance.sh"
build_validator="$script_dir/validate_two_surface_image_performance_build.sh"
profile_config_validator="$script_dir/validate_tuist_profile_config.sh"
fixture="$script_dir/fixtures/two-surface-image-performance/pass"

expect_fail() {
  local label="$1"
  local artifact_dir="$2"
  if "$validator" --artifact-dir "$artifact_dir" --legacy-public-only >/dev/null 2>&1; then
    echo "FAIL fixture unexpectedly passed: $label" >&2
    exit 1
  fi
}

expect_command_fail() {
  local label="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    echo "FAIL command unexpectedly passed: $label" >&2
    exit 1
  fi
}

"$validator" --artifact-dir "$fixture" --legacy-public-only >/dev/null
expect_command_fail \
  "publication mode must be explicit" \
  "$validator" \
  --artifact-dir "$fixture"
"$profile_config_validator" >/dev/null

trainer_baseline_five_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-trainer-baseline-five.XXXXXX")"
cp -R "$fixture/." "$trainer_baseline_five_dir/"
jq '
  .baseline.screening.responsivenessColdValid = 5 |
  .baseline.screening.responsivenessWarmValid = 5 |
  .baseline.screening.networkColdValid = 5 |
  .baseline.screening.networkWarmValid = 5
' "$trainer_baseline_five_dir/trainer-home.json" > "$trainer_baseline_five_dir/trainer-home.tmp"
mv "$trainer_baseline_five_dir/trainer-home.tmp" "$trainer_baseline_five_dir/trainer-home.json"
expect_fail "Trainer baseline must use six responsiveness samples" "$trainer_baseline_five_dir"

plist_fixture_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-plist.XXXXXX")"
cp "$script_dir/../TnT/Tuist/Config/Info.plist" "$plist_fixture_dir/Info.plist"
cp "$script_dir/../TnT/Tuist/Config/Info-Profile.plist" "$plist_fixture_dir/Info-Profile.plist"
/usr/libexec/PlistBuddy \
  -c 'Add :UnexpectedProfileOnlyKey string residue' \
  "$plist_fixture_dir/Info-Profile.plist"
expect_command_fail \
  "unexpected Profile plist delta" \
  "$profile_config_validator" \
  "$plist_fixture_dir/Info.plist" \
  "$plist_fixture_dir/Info-Profile.plist"

plist_type_fixture_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-plist-type.XXXXXX")"
cp "$script_dir/../TnT/Tuist/Config/Info.plist" "$plist_type_fixture_dir/Info.plist"
cp "$script_dir/../TnT/Tuist/Config/Info-Profile.plist" "$plist_type_fixture_dir/Info-Profile.plist"
for plist in "$plist_type_fixture_dir/Info.plist" "$plist_type_fixture_dir/Info-Profile.plist"; do
  /usr/libexec/PlistBuddy -c 'Delete :FirebaseAppDelegateProxyEnabled' "$plist"
  /usr/libexec/PlistBuddy -c 'Add :FirebaseAppDelegateProxyEnabled string false' "$plist"
done
expect_command_fail \
  "Firebase proxy flag is not Boolean" \
  "$profile_config_validator" \
  "$plist_type_fixture_dir/Info.plist" \
  "$plist_type_fixture_dir/Info-Profile.plist"

unexpected_file_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-unexpected-file.XXXXXX")"
cp -R "$fixture/." "$unexpected_file_dir/"
printf '%s\n' '{"device_id":"private-device"}' > "$unexpected_file_dir/cohort-private.json"
expect_fail "unexpected private file" "$unexpected_file_dir"

private_readme_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-private-readme.XXXXXX")"
cp -R "$fixture/." "$private_readme_dir/"
printf '%s\n' 'Local evidence: /Users/example/recording.trace' >> "$private_readme_dir/README.md"
expect_fail "private README path" "$private_readme_dir"

mixed_case_private_readme_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-private-readme-case.XXXXXX")"
cp -R "$fixture/." "$mixed_case_private_readme_dir/"
printf '%s\n' 'Local evidence: HTTPS://Internal/USERS/example/recording.TRACEV3' >> "$mixed_case_private_readme_dir/README.md"
expect_fail "mixed-case private README URL, path, and trace" "$mixed_case_private_readme_dir"

private_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-private.XXXXXX")"
cp -R "$fixture/." "$private_dir/"
jq '.diagnostic.trace_path_local = "/Users/example/run.trace"' "$private_dir/trainer-home.json" > "$private_dir/trainer-home.tmp"
mv "$private_dir/trainer-home.tmp" "$private_dir/trainer-home.json"
expect_fail "private trace leakage" "$private_dir"

mixed_case_private_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-private-case.XXXXXX")"
cp -R "$fixture/." "$mixed_case_private_dir/"
jq '.diagnostic.note = "Endpoint HTTPS://Internal/USERS/example/recording.TRACEV3 (private)"' \
  "$mixed_case_private_dir/trainer-home.json" > "$mixed_case_private_dir/trainer-home.tmp"
mv "$mixed_case_private_dir/trainer-home.tmp" "$mixed_case_private_dir/trainer-home.json"
expect_fail "mixed-case private JSON URL, path, and trace" "$mixed_case_private_dir"

mixed_case_raw_filename_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-private-raw-case.XXXXXX")"
cp -R "$fixture/." "$mixed_case_raw_filename_dir/"
jq '.diagnostic.note = "Raw archive SERVER-METRICS.JSON backup"' \
  "$mixed_case_raw_filename_dir/trainer-home.json" > "$mixed_case_raw_filename_dir/trainer-home.tmp"
mv "$mixed_case_raw_filename_dir/trainer-home.tmp" "$mixed_case_raw_filename_dir/trainer-home.json"
expect_fail "mixed-case private raw filename in JSON" "$mixed_case_raw_filename_dir"

privacy_alias_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-privacy-alias.XXXXXX")"
cp -R "$fixture/." "$privacy_alias_dir/"
jq '.diagnostic = {
  "server_url": "https://private-measurement-host.internal",
  "tracePath": "/private/tmp/secret-recording"
}' "$privacy_alias_dir/trainer-home.json" > "$privacy_alias_dir/trainer-home.tmp"
mv "$privacy_alias_dir/trainer-home.tmp" "$privacy_alias_dir/trainer-home.json"
expect_fail "private alias and host leakage" "$privacy_alias_dir"

private_device_digest_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-private-device-digest.XXXXXX")"
cp -R "$fixture/." "$private_device_digest_dir/"
jq '.source.deviceIdentifierDigest = "sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"' \
  "$private_device_digest_dir/trainer-home.json" > "$private_device_digest_dir/trainer-home.tmp"
mv "$private_device_digest_dir/trainer-home.tmp" "$private_device_digest_dir/trainer-home.json"
expect_fail "private device identity digest leakage" "$private_device_digest_dir"

private_value_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-private-value.XXXXXX")"
cp -R "$fixture/." "$private_value_dir/"
jq '.diagnostic = {
  "provenance": {"attempt": 1},
  "raw_server_metrics": {"requests": []}
}' "$private_value_dir/trainer-home.json" > "$private_value_dir/trainer-home.tmp"
mv "$private_value_dir/trainer-home.tmp" "$private_value_dir/trainer-home.json"
expect_fail "private provenance and raw server metrics" "$private_value_dir"

adopt_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-adopt.XXXXXX")"
cp -R "$fixture/." "$adopt_dir/"
jq '
  .verdict = "adopt" |
  .gates.userVisible = {"open": true, "reasons": ["warm terminal proxy"]} |
  .candidate = {
    "variant": "new-candidate",
    "confirmationOrder": ["ABBA", "BAAB", "ABBA"],
    "samplesPerVariant": 6,
    "sameProfileExecutable": true,
    "acceptancePassed": true,
    "guardrailsPassed": true,
    "screening": {
      "responsivenessColdValid": 6,
      "responsivenessWarmValid": 6,
      "networkColdValid": 6,
      "networkWarmValid": 6,
      "memorySeriesValid": 5,
      "memorySeriesLength": 6
    },
    "primaryMetrics": [
      {
        "name": "scenario_images_terminal_ms",
        "acceptance": "relative-20-and-absolute-100",
        "baselineP50": 600,
        "candidateP50": 590,
        "baselineMax": 700,
        "candidateMax": 700,
        "noiseBudget": 30
      },
      {
        "name": "origin_request_count",
        "acceptance": "eliminate-or-80-percent",
        "baselineP50": 3,
        "candidateP50": 0,
        "baselineMax": 3,
        "candidateMax": 0,
        "noiseBudget": 0
      }
    ],
    "guardrails": {
      "peakMemoryPassed": true,
      "memoryAccumulationPassed": true,
      "imageIdentityPassed": true,
      "safetyRegressionPassed": true,
      "latencyDispersionPassed": true,
      "cumulativePeakMedianBytes": {
        "baseline": 67108864,
        "candidate": 68157440,
        "delta": 1048576,
        "budget": 10485760
      },
      "idleAccumulation": {
        "baselineGrowthMedianBytes": -245712,
        "baselineGrowthMadBytes": 65536,
        "candidateGrowthMedianBytes": -704512,
        "noiseBudgetBytes": 3145728,
        "baselineSlopeMedianBytesPerReentry": -178466,
        "candidateSlopeMedianBytesPerReentry": -253366.85714285713,
        "slopeBudgetBytesPerReentry": 524288
      }
    },
    "invalidSamples": []
  }
' "$adopt_dir/trainee-home.json" > "$adopt_dir/trainee-home.tmp"
mv "$adopt_dir/trainee-home.tmp" "$adopt_dir/trainee-home.json"
jq '.screenVerdicts["trainee-home"] = "adopt"' "$adopt_dir/closeout.json" > "$adopt_dir/closeout.tmp"
mv "$adopt_dir/closeout.tmp" "$adopt_dir/closeout.json"
expect_fail "adopt below frozen threshold" "$adopt_dir"

valid_adopt_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-valid-adopt.XXXXXX")"
cp -R "$adopt_dir/." "$valid_adopt_dir/"
jq '
  .candidate.primaryMetrics[0].candidateP50 = 400 |
  .candidate.invalidSamples = [
    {"valid": false, "reason": "invalid attempt without count"},
    {"valid": false, "reason": "two invalid attempts", "count": 2}
  ]
' \
  "$valid_adopt_dir/trainee-home.json" > "$valid_adopt_dir/trainee-home.tmp"
mv "$valid_adopt_dir/trainee-home.tmp" "$valid_adopt_dir/trainee-home.json"
"$validator" --artifact-dir "$valid_adopt_dir" --legacy-public-only >/dev/null

unknown_public_field_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-unknown-field.XXXXXX")"
cp -R "$valid_adopt_dir/." "$unknown_public_field_dir/"
jq '.operatorEmail = "operator@example.com"' \
  "$unknown_public_field_dir/trainee-home.json" > "$unknown_public_field_dir/trainee-home.tmp"
mv "$unknown_public_field_dir/trainee-home.tmp" "$unknown_public_field_dir/trainee-home.json"
expect_fail "unknown public screen field" "$unknown_public_field_dir"

unknown_closeout_field_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-unknown-closeout.XXXXXX")"
cp -R "$valid_adopt_dir/." "$unknown_closeout_field_dir/"
jq '.claimScope.operatorEmail = "operator@example.com"' \
  "$unknown_closeout_field_dir/closeout.json" > "$unknown_closeout_field_dir/closeout.tmp"
mv "$unknown_closeout_field_dir/closeout.tmp" "$unknown_closeout_field_dir/closeout.json"
expect_fail "unknown public closeout field" "$unknown_closeout_field_dir"

contradictory_rejection_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-rejection.XXXXXX")"
cp -R "$valid_adopt_dir/." "$contradictory_rejection_dir/"
jq '
  .verdict = "reject-no-improvement" |
  .candidate.acceptancePassed = false
' "$contradictory_rejection_dir/trainee-home.json" > "$contradictory_rejection_dir/trainee-home.tmp"
mv "$contradictory_rejection_dir/trainee-home.tmp" "$contradictory_rejection_dir/trainee-home.json"
jq '.screenVerdicts["trainee-home"] = "reject-no-improvement"' \
  "$contradictory_rejection_dir/closeout.json" > "$contradictory_rejection_dir/closeout.tmp"
mv "$contradictory_rejection_dir/closeout.tmp" "$contradictory_rejection_dir/closeout.json"
expect_fail "reject-no-improvement contradicts passing metrics" "$contradictory_rejection_dir"

partial_rejection_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-partial-rejection.XXXXXX")"
cp -R "$valid_adopt_dir/." "$partial_rejection_dir/"
jq '
  .verdict = "reject-no-improvement" |
  .candidate.acceptancePassed = false |
  .candidate.primaryMetrics |= map(
    .candidateP50 = .baselineP50 |
    .candidateMax = .baselineMax
  ) |
  del(.candidate.variant)
' "$partial_rejection_dir/trainee-home.json" > "$partial_rejection_dir/trainee-home.tmp"
mv "$partial_rejection_dir/trainee-home.tmp" "$partial_rejection_dir/trainee-home.json"
jq '.screenVerdicts["trainee-home"] = "reject-no-improvement"' \
  "$partial_rejection_dir/closeout.json" > "$partial_rejection_dir/closeout.tmp"
mv "$partial_rejection_dir/closeout.tmp" "$partial_rejection_dir/closeout.json"
expect_fail "non-adopt candidate still requires complete evidence" "$partial_rejection_dir"

inflated_noise_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-inflated-noise.XXXXXX")"
cp -R "$valid_adopt_dir/." "$inflated_noise_dir/"
jq '.candidate.primaryMetrics[0].noiseBudget = 600' \
  "$inflated_noise_dir/trainee-home.json" > "$inflated_noise_dir/trainee-home.tmp"
mv "$inflated_noise_dir/trainee-home.tmp" "$inflated_noise_dir/trainee-home.json"
expect_fail "responsiveness noise budget is not derived from baseline" "$inflated_noise_dir"

duplicate_primary_metric_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-duplicate-primary-metric.XXXXXX")"
cp -R "$valid_adopt_dir/." "$duplicate_primary_metric_dir/"
jq '.candidate.primaryMetrics += [.candidate.primaryMetrics[0]]' \
  "$duplicate_primary_metric_dir/trainee-home.json" > "$duplicate_primary_metric_dir/trainee-home.tmp"
mv "$duplicate_primary_metric_dir/trainee-home.tmp" "$duplicate_primary_metric_dir/trainee-home.json"
expect_fail "published primary metric names must be exact and unique" "$duplicate_primary_metric_dir"

null_metric_comparison_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-metric-null-comparison.XXXXXX")"
cp -R "$valid_adopt_dir/." "$null_metric_comparison_dir/"
jq '.candidate.primaryMetrics[0].candidateMax = null' \
  "$null_metric_comparison_dir/trainee-home.json" > "$null_metric_comparison_dir/trainee-home.tmp"
mv "$null_metric_comparison_dir/trainee-home.tmp" "$null_metric_comparison_dir/trainee-home.json"
expect_fail "metric null comparison operand" "$null_metric_comparison_dir"

nonfinite_metric_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-metric-infinity.XXXXXX")"
cp -R "$valid_adopt_dir/." "$nonfinite_metric_dir/"
python3 - "$nonfinite_metric_dir/trainee-home.json" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
path.write_text(
    path.read_text().replace('"baselineP50": 600', '"baselineP50": Infinity', 1)
)
PY
expect_fail "metric contains non-standard Infinity" "$nonfinite_metric_dir"

contradictory_memory_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-memory-arithmetic.XXXXXX")"
cp -R "$valid_adopt_dir/." "$contradictory_memory_dir/"
jq '.candidate.guardrails.cumulativePeakMedianBytes.delta = 1' \
  "$contradictory_memory_dir/trainee-home.json" > "$contradictory_memory_dir/trainee-home.tmp"
mv "$contradictory_memory_dir/trainee-home.tmp" "$contradictory_memory_dir/trainee-home.json"
expect_fail "contradictory memory arithmetic" "$contradictory_memory_dir"

hidden_budget_violation_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-memory-budget.XXXXXX")"
cp -R "$valid_adopt_dir/." "$hidden_budget_violation_dir/"
jq '
  .candidate.guardrails.cumulativePeakMedianBytes.candidate = 87031808 |
  .candidate.guardrails.cumulativePeakMedianBytes.delta = 19922944 |
  .candidate.guardrails.peakMemoryPassed = true
' "$hidden_budget_violation_dir/trainee-home.json" > "$hidden_budget_violation_dir/trainee-home.tmp"
mv "$hidden_budget_violation_dir/trainee-home.tmp" "$hidden_budget_violation_dir/trainee-home.json"
expect_fail "hidden memory budget violation" "$hidden_budget_violation_dir"

contradictory_boolean_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-memory-boolean.XXXXXX")"
cp -R "$valid_adopt_dir/." "$contradictory_boolean_dir/"
jq '.candidate.guardrails.peakMemoryPassed = false' \
  "$contradictory_boolean_dir/trainee-home.json" > "$contradictory_boolean_dir/trainee-home.tmp"
mv "$contradictory_boolean_dir/trainee-home.tmp" "$contradictory_boolean_dir/trainee-home.json"
expect_fail "contradictory memory boolean" "$contradictory_boolean_dir"

missing_memory_number_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-memory-missing.XXXXXX")"
cp -R "$valid_adopt_dir/." "$missing_memory_number_dir/"
jq 'del(.candidate.guardrails.cumulativePeakMedianBytes.budget)' \
  "$missing_memory_number_dir/trainee-home.json" > "$missing_memory_number_dir/trainee-home.tmp"
mv "$missing_memory_number_dir/trainee-home.tmp" "$missing_memory_number_dir/trainee-home.json"
expect_fail "missing memory numeric field" "$missing_memory_number_dir"

nonnumeric_memory_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-memory-nonnumeric.XXXXXX")"
cp -R "$valid_adopt_dir/." "$nonnumeric_memory_dir/"
jq '.candidate.guardrails.cumulativePeakMedianBytes.candidate = "68157440"' \
  "$nonnumeric_memory_dir/trainee-home.json" > "$nonnumeric_memory_dir/trainee-home.tmp"
mv "$nonnumeric_memory_dir/trainee-home.tmp" "$nonnumeric_memory_dir/trainee-home.json"
expect_fail "non-numeric memory field" "$nonnumeric_memory_dir"

wrong_memory_budget_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-memory-wrong-budget.XXXXXX")"
cp -R "$valid_adopt_dir/." "$wrong_memory_budget_dir/"
jq '.candidate.guardrails.cumulativePeakMedianBytes.budget = 1' \
  "$wrong_memory_budget_dir/trainee-home.json" > "$wrong_memory_budget_dir/trainee-home.tmp"
mv "$wrong_memory_budget_dir/trainee-home.tmp" "$wrong_memory_budget_dir/trainee-home.json"
expect_fail "memory budget differs from frozen contract" "$wrong_memory_budget_dir"

wrong_memory_noise_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-memory-noise.XXXXXX")"
cp -R "$valid_adopt_dir/." "$wrong_memory_noise_dir/"
jq '.candidate.guardrails.idleAccumulation.noiseBudgetBytes = 1' \
  "$wrong_memory_noise_dir/trainee-home.json" > "$wrong_memory_noise_dir/trainee-home.tmp"
mv "$wrong_memory_noise_dir/trainee-home.tmp" "$wrong_memory_noise_dir/trainee-home.json"
expect_fail "memory noise budget is not recomputed from baseline evidence" "$wrong_memory_noise_dir"

hidden_memory_growth_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-memory-growth.XXXXXX")"
cp -R "$valid_adopt_dir/." "$hidden_memory_growth_dir/"
jq '
  .candidate.guardrails.idleAccumulation.candidateGrowthMedianBytes = 99999999 |
  .candidate.guardrails.memoryAccumulationPassed = true
' "$hidden_memory_growth_dir/trainee-home.json" > "$hidden_memory_growth_dir/trainee-home.tmp"
mv "$hidden_memory_growth_dir/trainee-home.tmp" "$hidden_memory_growth_dir/trainee-home.json"
expect_fail "hidden idle growth violation" "$hidden_memory_growth_dir"

hidden_memory_slope_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-memory-slope.XXXXXX")"
cp -R "$valid_adopt_dir/." "$hidden_memory_slope_dir/"
jq '
  .candidate.guardrails.idleAccumulation.candidateSlopeMedianBytesPerReentry = 99999999 |
  .candidate.guardrails.memoryAccumulationPassed = true
' "$hidden_memory_slope_dir/trainee-home.json" > "$hidden_memory_slope_dir/trainee-home.tmp"
mv "$hidden_memory_slope_dir/trainee-home.tmp" "$hidden_memory_slope_dir/trainee-home.json"
expect_fail "hidden idle slope violation" "$hidden_memory_slope_dir"

missing_memory_slope_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-memory-slope-missing.XXXXXX")"
cp -R "$valid_adopt_dir/." "$missing_memory_slope_dir/"
jq 'del(.candidate.guardrails.idleAccumulation.candidateSlopeMedianBytesPerReentry)' \
  "$missing_memory_slope_dir/trainee-home.json" > "$missing_memory_slope_dir/trainee-home.tmp"
mv "$missing_memory_slope_dir/trainee-home.tmp" "$missing_memory_slope_dir/trainee-home.json"
expect_fail "missing idle slope" "$missing_memory_slope_dir"

null_memory_slope_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-memory-slope-null.XXXXXX")"
cp -R "$valid_adopt_dir/." "$null_memory_slope_dir/"
jq '.candidate.guardrails.idleAccumulation.candidateSlopeMedianBytesPerReentry = null' \
  "$null_memory_slope_dir/trainee-home.json" > "$null_memory_slope_dir/trainee-home.tmp"
mv "$null_memory_slope_dir/trainee-home.tmp" "$null_memory_slope_dir/trainee-home.json"
expect_fail "null idle slope" "$null_memory_slope_dir"

nonnumeric_memory_slope_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-memory-slope-string.XXXXXX")"
cp -R "$valid_adopt_dir/." "$nonnumeric_memory_slope_dir/"
jq '.candidate.guardrails.idleAccumulation.candidateSlopeMedianBytesPerReentry = "0"' \
  "$nonnumeric_memory_slope_dir/trainee-home.json" > "$nonnumeric_memory_slope_dir/trainee-home.tmp"
mv "$nonnumeric_memory_slope_dir/trainee-home.tmp" "$nonnumeric_memory_slope_dir/trainee-home.json"
expect_fail "non-numeric idle slope" "$nonnumeric_memory_slope_dir"

wrong_metric_acceptance_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-metric-acceptance.XXXXXX")"
cp -R "$valid_adopt_dir/." "$wrong_metric_acceptance_dir/"
jq '.candidate.primaryMetrics[0].acceptance = "hitch-good-or-30-percent"' \
  "$wrong_metric_acceptance_dir/trainee-home.json" > "$wrong_metric_acceptance_dir/trainee-home.tmp"
mv "$wrong_metric_acceptance_dir/trainee-home.tmp" "$wrong_metric_acceptance_dir/trainee-home.json"
expect_fail "metric name uses another metric acceptance rule" "$wrong_metric_acceptance_dir"

unexpected_metric_name_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-metric-name.XXXXXX")"
cp -R "$valid_adopt_dir/." "$unexpected_metric_name_dir/"
jq '.candidate.primaryMetrics += [{
  "name": "scenario_image_terminal_ms",
  "acceptance": "relative-20-and-absolute-100",
  "baselineP50": 600,
  "candidateP50": 400,
  "baselineMax": 700,
  "candidateMax": 500,
  "noiseBudget": 30
}]' \
  "$unexpected_metric_name_dir/trainee-home.json" > "$unexpected_metric_name_dir/trainee-home.tmp"
mv "$unexpected_metric_name_dir/trainee-home.tmp" "$unexpected_metric_name_dir/trainee-home.json"
expect_fail "unexpected or misspelled metric name" "$unexpected_metric_name_dir"

missing_variant_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-variant-missing.XXXXXX")"
cp -R "$valid_adopt_dir/." "$missing_variant_dir/"
jq 'del(.candidate.variant)' \
  "$missing_variant_dir/trainee-home.json" > "$missing_variant_dir/trainee-home.tmp"
mv "$missing_variant_dir/trainee-home.tmp" "$missing_variant_dir/trainee-home.json"
expect_fail "missing candidate variant" "$missing_variant_dir"

unexpected_variant_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-variant-unexpected.XXXXXX")"
cp -R "$valid_adopt_dir/." "$unexpected_variant_dir/"
jq '.candidate.variant = "unexpected-candidate"' \
  "$unexpected_variant_dir/trainee-home.json" > "$unexpected_variant_dir/trainee-home.tmp"
mv "$unexpected_variant_dir/trainee-home.tmp" "$unexpected_variant_dir/trainee-home.json"
expect_fail "unexpected candidate variant" "$unexpected_variant_dir"

missing_cache_state_group_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-group-missing.XXXXXX")"
cp -R "$valid_adopt_dir/." "$missing_cache_state_group_dir/"
jq '.candidate.screening.responsivenessWarmValid = 0' \
  "$missing_cache_state_group_dir/trainee-home.json" > "$missing_cache_state_group_dir/trainee-home.tmp"
mv "$missing_cache_state_group_dir/trainee-home.tmp" "$missing_cache_state_group_dir/trainee-home.json"
expect_fail "missing candidate warm group" "$missing_cache_state_group_dir"

duplicate_cache_state_group_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-group-duplicate.XXXXXX")"
cp -R "$valid_adopt_dir/." "$duplicate_cache_state_group_dir/"
jq '.candidate.screening.responsivenessWarmValid = 7' \
  "$duplicate_cache_state_group_dir/trainee-home.json" > "$duplicate_cache_state_group_dir/trainee-home.tmp"
mv "$duplicate_cache_state_group_dir/trainee-home.tmp" "$duplicate_cache_state_group_dir/trainee-home.json"
expect_fail "duplicate candidate warm group" "$duplicate_cache_state_group_dir"

missing_evidence_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-missing-evidence.XXXXXX")"
cp -R "$valid_adopt_dir/." "$missing_evidence_dir/"
jq 'del(.candidate.screening.memorySeriesValid)' \
  "$missing_evidence_dir/trainee-home.json" > "$missing_evidence_dir/trainee-home.tmp"
mv "$missing_evidence_dir/trainee-home.tmp" "$missing_evidence_dir/trainee-home.json"
expect_fail "adopt missing candidate memory evidence" "$missing_evidence_dir"

missing_metric_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-missing-metric.XXXXXX")"
cp -R "$valid_adopt_dir/." "$missing_metric_dir/"
jq '.candidate.primaryMetrics |= map(select(.name != "scenario_images_terminal_ms"))' \
  "$missing_metric_dir/trainee-home.json" > "$missing_metric_dir/trainee-home.tmp"
mv "$missing_metric_dir/trainee-home.tmp" "$missing_metric_dir/trainee-home.json"
expect_fail "adopt missing terminal metric" "$missing_metric_dir"

source_overclaim_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-source-overclaim.XXXXXX")"
cp -R "$valid_adopt_dir/." "$source_overclaim_dir/"
jq '.source.finalCommitEquivalent = true' \
  "$source_overclaim_dir/trainee-home.json" > "$source_overclaim_dir/trainee-home.tmp"
mv "$source_overclaim_dir/trainee-home.tmp" "$source_overclaim_dir/trainee-home.json"
expect_fail "source attestation overclaim" "$source_overclaim_dir"

missing_attestation_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-missing-attestation.XXXXXX")"
cp -R "$valid_adopt_dir/." "$missing_attestation_dir/"
jq 'del(.source.sourceAttestationLimitation)' \
  "$missing_attestation_dir/trainer-home.json" > "$missing_attestation_dir/trainer-home.tmp"
mv "$missing_attestation_dir/trainer-home.tmp" "$missing_attestation_dir/trainer-home.json"
expect_fail "missing source attestation limitation" "$missing_attestation_dir"

invalid_sample_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-invalid-sample.XXXXXX")"
cp -R "$valid_adopt_dir/." "$invalid_sample_dir/"
jq '.candidate.invalidSamples = [{"valid": true, "reason": ""}]' \
  "$invalid_sample_dir/trainee-home.json" > "$invalid_sample_dir/trainee-home.tmp"
mv "$invalid_sample_dir/trainee-home.tmp" "$invalid_sample_dir/trainee-home.json"
expect_fail "adopt invalid-sample contamination" "$invalid_sample_dir"

malformed_count_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-malformed-count.XXXXXX")"
cp -R "$valid_adopt_dir/." "$malformed_count_dir/"
jq '.candidate.invalidSamples = [{"valid": false, "reason": "invalid count", "count": 0}]' \
  "$malformed_count_dir/trainee-home.json" > "$malformed_count_dir/trainee-home.tmp"
mv "$malformed_count_dir/trainee-home.tmp" "$malformed_count_dir/trainee-home.json"
expect_fail "adopt malformed invalid-sample count" "$malformed_count_dir"

build_dir="$(mktemp -d "${TMPDIR:-/tmp}/two-surface-build-validator.XXXXXX")"
profile_binary="$build_dir/Profile App"
release_binary="$build_dir/Release App"
profile_markers=(
  "historical-baseline"
  "existing-candidate"
  "current-baseline"
  "new-candidate"
  "TNTImagePerformanceScreen"
  "TNTImagePerformanceVariant"
  "TNTImagePerformanceDate"
  "TNTResetImageCaches"
  "TNTAutomateImagePerformanceMemorySeries"
  "TNTAutomateImagePerformanceResponsiveness"
  "ImageResponsivenessAutomationCompleted"
  "ImageMemorySample"
  "ImageMemorySeriesCompleted"
  "image.cache.reset"
)
printf '%s\n' "${profile_markers[@]}" > "$profile_binary"
printf '%s\n' "release-clean" > "$release_binary"
"$build_validator" \
  --profile-binary "$profile_binary" \
  --release-binary "$release_binary" >/dev/null

profile_without_reset="$build_dir/Profile Missing Reset"
grep -Fv "image.cache.reset" "$profile_binary" > "$profile_without_reset"
expect_command_fail \
  "Profile missing reset behavior marker" \
  "$build_validator" \
  --profile-binary "$profile_without_reset" \
  --release-binary "$release_binary"

release_with_reset="$build_dir/Release Reset Leak"
printf '%s\n' "release-clean" "image.cache.reset" > "$release_with_reset"
expect_command_fail \
  "Release reset behavior marker leak" \
  "$build_validator" \
  --profile-binary "$profile_binary" \
  --release-binary "$release_with_reset"

expect_command_fail \
  "missing Profile binary" \
  "$build_validator" \
  --profile-binary "$build_dir/does-not-exist" \
  --release-binary "$release_binary"

echo "PASS two-surface evaluator regression fixtures"
