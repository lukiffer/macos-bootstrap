#!/usr/bin/env bash
#
# Fails when a .bats file has a `[[ ... ]]` assertion line without `|| false`. Under bash 3.2 (macOS /bin/bash, which
# `make unit` uses), a failing `[[ ... ]]` that is not the last command of a test does not fail the test, because bats
# relies on errexit and bash 3.2 ignores it for `[[ ]]`. `|| false` makes the assertion count.
#
# Usage: test/check-bats-assertions.sh [directory]   (default: test/unit)

set -eo pipefail

REPO_PATH="$(
  cd "$(dirname "${BASH_SOURCE[0]}")/.."
  pwd -P
)"
SEARCH_PATH="${1:-$REPO_PATH/test/unit}"

# A line that starts with `[[` and does not end with `|| false`.
offenders="$(grep -nE '^[[:space:]]*\[\[ ' "$SEARCH_PATH"/*.bats | grep -vE '\|\| false$' || true)"

if [ -n "$offenders" ]; then
  echo >&2 "These assertions need '|| false' at the end of the line (bash 3.2 ignores a failing [[ ]] in the middle of a test):"
  echo >&2 "$offenders"
  exit 1
fi
echo "Every [[ ]] assertion in the bats files ends with '|| false'."
