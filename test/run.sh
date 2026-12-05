#!/usr/bin/env bash
#
# Runs one part of the test suite. See the Testing section of the README.
#
# Usage: test/run.sh <lint|unit|packages|e2e-tart> [arguments for the part]

set -eo pipefail

REPO_PATH="$(
  cd "$(dirname "${BASH_SOURCE[0]}")/.."
  pwd -P
)"

# The bats-core release that `unit` downloads when bats is not on the PATH.
BATS_VERSION="v1.14.0"

# Prints every shell script in the repository, one per line.
function list_scripts() {
  cd "$REPO_PATH"
  echo bootstrap.sh
  echo init.sh
  find modules test -path test/.cache -prune -o -type f \( -name '*.sh' -o -name '*.bats' \) -print | sort
}

function run_lint() {
  cd "$REPO_PATH"
  echo "Running shellcheck on every script..."
  local -a scripts=()
  local script
  while IFS= read -r script; do
    scripts+=("$script")
  done < <(list_scripts)
  shellcheck --external-sources "${scripts[@]}"
  echo "shellcheck passed on ${#scripts[@]} scripts."

  bash "$REPO_PATH/test/check-bats-assertions.sh"

  echo "Running the pre-commit hooks..."
  pre-commit run --all-files --show-diff-on-failure
}

# Prints the path of a bats executable, downloading bats-core when bats is not on the PATH.
function find_bats() {
  if hash bats 2>/dev/null; then
    command -v bats
    return
  fi

  local -r bats_path="$REPO_PATH/test/.cache/bats-core-$BATS_VERSION"
  if [ ! -x "$bats_path/bin/bats" ]; then
    echo >&2 "Downloading bats-core $BATS_VERSION..."
    rm -rf "$bats_path"
    git clone --quiet --depth 1 --branch "$BATS_VERSION" https://github.com/bats-core/bats-core.git "$bats_path"
  fi
  echo "$bats_path/bin/bats"
}

function run_unit() {
  local -r bats="$(find_bats)"

  # On macOS, run the tests with /bin/bash (bash 3.2), which is the bash that runs the bootstrap on a new Mac. Every
  # script and test that runs `bash`, and bats itself, finds it first on the PATH.
  if [ "$(uname -s)" == "Darwin" ]; then
    local -r shim_path="$(mktemp -d)"
    ln -s /bin/bash "$shim_path/bash"
    export PATH="$shim_path:$PATH"
    export MACOSBS_TEST_EXPECTED_BASH_VERSION="3"
    echo "Running the unit tests with $(bash -c 'echo "bash $BASH_VERSION"')."
  fi

  bash "$bats" --print-output-on-failure "$@" "$REPO_PATH/test/unit"
}

function run_packages() {
  bash "$REPO_PATH/test/homebrew/check-packages.sh" "$@"
}

function run_e2e_tart() {
  bash "$REPO_PATH/test/e2e/tart.sh" "$@"
}

function main() {
  local -r part="$1"
  shift || true

  case "$part" in
    lint) run_lint "$@" ;;
    unit) run_unit "$@" ;;
    packages) run_packages "$@" ;;
    e2e-tart) run_e2e_tart "$@" ;;
    *)
      echo >&2 "Usage: test/run.sh <lint|unit|packages|e2e-tart> [arguments]"
      return 1
      ;;
  esac
}

main "$@"
