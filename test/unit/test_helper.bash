#!/usr/bin/env bash
# Shared setup for the unit tests. Each test gets an empty home directory and a directory of stub commands first on
# the PATH. A stub records each call, one line per call, in $STUB_LOG.

bats_require_minimum_version 1.5.0

REPO_PATH="$(cd "$BATS_TEST_DIRNAME/../.." && pwd -P)"
export REPO_PATH

function common_setup() {
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
  STUB_PATH="$BATS_TEST_TMPDIR/stubs"
  mkdir -p "$STUB_PATH"
  export STUB_LOG="$BATS_TEST_TMPDIR/stub.log"
  : > "$STUB_LOG"
  export PATH="$STUB_PATH:$PATH"

  # Nothing from the environment that runs the tests may answer a prompt.
  local name
  for name in $(compgen -e | grep '^MACOSBS__' || true); do
    unset "$name"
  done
}

# Creates a stub command that records its arguments and then runs the given shell code (default: exit 0).
#
# Usage: stub <command> [shell code]
function stub() {
  local -r name="$1"
  local -r body="${2:-exit 0}"
  cat > "$STUB_PATH/$name" <<STUB
#!/usr/bin/env bash
echo "$name \$*" >> "\$STUB_LOG"
$body
STUB
  chmod +x "$STUB_PATH/$name"
}

# Prints the recorded calls.
function stub_calls() {
  cat "$STUB_LOG"
}
