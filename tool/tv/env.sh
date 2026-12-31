# Sourced by the scripts in this folder: finds the Flutter SDK of this project.
#
# The project patches Flutter itself (lib/scripts/patch.ps1), so it needs an SDK
# of its own. Set PILIPLUS_FLUTTER to use another folder than the default one.
TV_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
TV_FLUTTER_VERSION="$(sed -nE 's/.*"flutter": *"([^"]+)".*/\1/p' "$TV_REPO/.fvmrc")"
export FLUTTER_ROOT="${PILIPLUS_FLUTTER:-$HOME/fvm/versions/$TV_FLUTTER_VERSION-piliplus}"
export PATH="$FLUTTER_ROOT/bin:$PATH"
export GITHUB_WORKSPACE="$TV_REPO"

# Android Studio's SDK and a JDK 21, unless the shell already names others.
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
if [ -z "${JAVA_HOME:-}" ] && [ -d "/Applications/Android Studio.app/Contents/jbr/Contents/Home" ]; then
  export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
fi

# Flutter writes into these files of upstream at every build. Leaves them as
# they were, unless they had changes before.
if git -C "$TV_REPO" diff --quiet -- macos/Flutter; then
  trap 'git -C "$TV_REPO" checkout -q -- macos/Flutter' EXIT
fi
