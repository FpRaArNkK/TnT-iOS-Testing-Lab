#!/usr/bin/env bash

set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
profile_config_validator="$script_dir/validate_tuist_profile_config.sh"

usage() {
  cat >&2 <<'USAGE'
Usage: validate_two_surface_image_performance_build.sh \
  [--profile-binary <path>] \
  --release-binary <path>
USAGE
}

fail() {
  echo "Two-surface build validation failed: $*" >&2
  exit 1
}

profile_binary=""
release_binary=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile-binary) profile_binary="${2:-}"; shift 2 ;;
    --release-binary) release_binary="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
  esac
done

[[ -n "$release_binary" ]] || { usage; exit 2; }
if [[ -n "$profile_binary" ]]; then
  [[ -f "$profile_binary" && ! -L "$profile_binary" ]] \
    || fail "Profile binary not found or is not a regular file: $profile_binary"
fi
[[ -f "$release_binary" && ! -L "$release_binary" ]] \
  || fail "Release binary not found or is not a regular file: $release_binary"
command -v strings >/dev/null || fail "strings is required"

"$profile_config_validator"

profile_strings=""
if [[ -n "$profile_binary" ]]; then
  profile_strings="$(strings "$profile_binary")"
fi
release_strings="$(strings "$release_binary")"

required_profile_markers=(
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

for marker in "${required_profile_markers[@]}"; do
  if [[ -n "$profile_binary" ]]; then
    grep -Fq "$marker" <<<"$profile_strings" \
      || fail "Profile binary is missing runtime marker: $marker"
  fi
  if grep -Fq "$marker" <<<"$release_strings"; then
    fail "Release binary contains Profile-only runtime marker: $marker"
  fi
done

echo "Two-surface build validation passed"
