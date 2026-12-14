#!/usr/bin/env bash
# Test AdMobKitCore without the Google SDK.
# SwiftPM rewrites Package.resolved when the Google pins are absent from the
# manifest, so this script restores the lockfile afterwards.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

backup="$(mktemp)"
if [[ -f Package.resolved ]]; then
  cp Package.resolved "$backup"
fi
restore() {
  if [[ -s "$backup" ]]; then
    cp "$backup" "$ROOT/Package.resolved"
  fi
  rm -f "$backup"
}
trap restore EXIT

export SWIFT_ADMOB_KIT_GOOGLE=0
swift test --filter AdMobKitCoreTests "$@"
