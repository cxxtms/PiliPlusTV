#!/usr/bin/env bash
# Builds the debug app for a TV: its own package ("PiliPlus TV debug"), signed
# with the debug key, next to the released one. It is Flutter's profile build,
# because the debug mode runs uncompiled code and is far too slow on a TV.
#
#   tool/tv/build_debug.sh [android-arm|android-arm64]    (default: android-arm,
#                                                          for a Chromecast)
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/env.sh"
cd "$TV_REPO"

version_name="$(sed -nE 's/^versionName *= *//p' tool/tv/ci/version.properties)"
version_code="$(git rev-list --count HEAD)"
flutter build apk --profile \
  --target-platform "${1:-android-arm}" \
  --build-name "$version_name" \
  --build-number "$version_code" \
  --dart-define "pili.name=$version_name" \
  --dart-define "pili.code=$version_code" \
  --dart-define "pili.hash=$(git rev-parse HEAD)" \
  --dart-define "pili.time=$(date +%s)"
