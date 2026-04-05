#!/usr/bin/env bash

set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
repository_root="$(cd "$script_dir/.." && pwd)"
base_plist="${1:-$repository_root/TnT/Tuist/Config/Info.plist}"
profile_plist="${2:-$repository_root/TnT/Tuist/Config/Info-Profile.plist}"

fail() {
  echo "Tuist Profile config validation failed: $*" >&2
  exit 1
}

for plist in "$base_plist" "$profile_plist"; do
  [[ -f "$plist" ]] || fail "plist not found: $plist"
  plutil -lint "$plist" >/dev/null || fail "invalid plist: $plist"

  proxy_enabled="$(/usr/libexec/PlistBuddy -c 'Print :FirebaseAppDelegateProxyEnabled' "$plist" 2>/dev/null)" \
    || fail "FirebaseAppDelegateProxyEnabled is missing: $plist"
  [[ "$proxy_enabled" == "false" ]] \
    || fail "FirebaseAppDelegateProxyEnabled must be Boolean false: $plist"
done

python3 - "$base_plist" "$profile_plist" <<'PY'
import plistlib
import sys
from pathlib import Path

base_path = Path(sys.argv[1])
profile_path = Path(sys.argv[2])

with base_path.open("rb") as file:
    base = plistlib.load(file)
with profile_path.open("rb") as file:
    profile = plistlib.load(file)

allowed_profile_ats = {"NSAllowsArbitraryLoads": True}
proxy_key = "FirebaseAppDelegateProxyEnabled"

for path, plist in ((base_path, base), (profile_path, profile)):
    if plist.get(proxy_key) is not False:
        raise SystemExit(
            "Tuist Profile config validation failed: "
            f"{proxy_key} must be Boolean false: {path}"
        )

if "NSAppTransportSecurity" in base:
    raise SystemExit(
        "Tuist Profile config validation failed: "
        "base plist must not enable Profile-only ATS"
    )

profile_ats = profile.pop("NSAppTransportSecurity", None)
if profile_ats != allowed_profile_ats:
    raise SystemExit(
        "Tuist Profile config validation failed: "
        "Profile ATS delta must be exactly NSAllowsArbitraryLoads=true"
    )

if base != profile:
    differing_keys = sorted(
        key for key in set(base) | set(profile) if base.get(key) != profile.get(key)
    )
    raise SystemExit(
        "Tuist Profile config validation failed: "
        f"unexpected plist differences: {', '.join(differing_keys)}"
    )
PY

echo "Tuist Profile config validation passed"
