#!/usr/bin/env bash
# Gets the Flutter SDK this project pins and applies the project's patches to it.
# Run it once, and again after an upstream merge that changes .fvmrc or lib/scripts.
#
#   tool/tv/setup.sh
#
# Needs git and pwsh (PowerShell, for the upstream patch script).
set -euo pipefail
source "$(dirname "$0")/env.sh"

command -v pwsh > /dev/null || { echo "pwsh is missing: brew install powershell" >&2; exit 1; }

if [ ! -d "$FLUTTER_ROOT/.git" ]; then
  echo "Getting Flutter $TV_FLUTTER_VERSION into $FLUTTER_ROOT"
  git clone -q --depth 1 -b "$TV_FLUTTER_VERSION" https://github.com/flutter/flutter.git "$FLUTTER_ROOT"
fi

cd "$TV_REPO"
pwsh -NoProfile -File lib/scripts/patch.ps1 android
