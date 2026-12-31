#!/usr/bin/env bash
# Merges the current main branch of upstream (lemonteaau/PiliPlus) into this one
# and says what to look at. Nothing is pushed.
#
#   tool/tv/sync_upstream.sh
set -euo pipefail
cd "$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"

upstream=https://github.com/lemonteaau/PiliPlus.git
# Upstream's workflows are left out here: they would run in this repository too.
not_ours=(.github/workflows ':!.github/workflows/release.yml')

if [ -e "$(git rev-parse --git-path MERGE_HEAD)" ]; then
  echo "A merge is under way. Finish it (git commit) or drop it (git merge --abort)." >&2
  exit 1
fi
git diff --quiet HEAD || { echo "Commit or stash your changes first." >&2; exit 1; }
git remote get-url upstream > /dev/null 2>&1 || git remote add upstream "$upstream"
git fetch -q --no-tags upstream main
if git merge-base --is-ancestor upstream/main HEAD; then
  echo "Nothing new upstream."
  exit 0
fi

git log -n 30 --oneline --no-merges HEAD..upstream/main
git merge --no-ff --no-commit upstream/main || true
if [ ! -e "$(git rev-parse --git-path MERGE_HEAD)" ]; then
  echo "Git could not start the merge, see above. Nothing was changed." >&2
  exit 1
fi
git rm -r -q -f --ignore-unmatch -- "${not_ours[@]}"

if [ -n "$(git diff --name-only --diff-filter=U)" ]; then
  echo "Solve these conflicts by hand, then: git add <files> && git commit" >&2
  git diff --name-only --diff-filter=U >&2
  exit 1
fi
git commit -q --no-edit

echo "Merged. Upstream is now at $(sed -nE 's/^version: *([0-9.]+).*/\1/p' pubspec.yaml)."
echo "Next: tool/tv/setup.sh, then (cd tool/tv/ci && ./gradlew testDebugUnitTest),"
echo "a new versionName in tool/tv/ci/version.properties, and push."
