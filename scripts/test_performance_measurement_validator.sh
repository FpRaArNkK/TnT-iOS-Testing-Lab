#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
validator="$repo_root/scripts/validate_performance_measurement_artifacts.sh"
fixtures="$repo_root/scripts/fixtures/performance-measurement"

fail() {
  echo "Performance measurement validator test failed: $*" >&2
  exit 1
}

"$validator" \
  --stage readiness \
  --artifact "$fixtures/readiness-pass.json" >/dev/null

for fixture in "$fixtures"/readiness-fail-*.json; do
  if "$validator" --stage readiness --artifact "$fixture" >/dev/null 2>&1; then
    fail "negative fixture unexpectedly passed: $(basename "$fixture")"
  fi
done

echo "PASS performance measurement validator fixtures"
