#!/usr/bin/env bats
# Each test runs in its own subshell, so exports in a test do not leak (SC2030, SC2031). Single quotes hold code for
# stubs and fake modules (SC2016).
# shellcheck disable=SC2016,SC2030,SC2031

load test_helper

function setup() {
  common_setup
  # shellcheck source=../../bootstrap.sh
  . "$REPO_PATH/bootstrap.sh"
  STATE_PATH="$BATS_TEST_TMPDIR/state"
  mkdir -p "$STATE_PATH"
}

# Creates a module in a copy of the repository's layout, and points bootstrap.sh at it.
#
# Usage: fake_module <name> <body of install()>
function fake_module() {
  SCRIPT_PATH="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$SCRIPT_PATH/modules/@utils" "$SCRIPT_PATH/modules/$1"
  cp "$REPO_PATH/modules/@utils/utils.sh" "$SCRIPT_PATH/modules/@utils/utils.sh"
  cat > "$SCRIPT_PATH/modules/$1/install.sh" <<MODULE
function describe_actions() {
  echo "   Do something"
}

function install() {
$2
}
MODULE
}

# module_override_name and should_run_module

@test "the override name is the module name in upper case with _ for -" {
  [ "$(module_override_name aws-cli)" == "MACOSBS__RUN_AWS_CLI" ]
  [ "$(module_override_name 1password)" == "MACOSBS__RUN_1PASSWORD" ]
  [ "$(module_override_name macos-dock-clear)" == "MACOSBS__RUN_MACOS_DOCK_CLEAR" ]
}

@test "a module's own override answers its prompt" {
  export MACOSBS__RUN_AWS_CLI=true
  run --separate-stderr should_run_module aws-cli < /dev/null
  [ "$status" -eq 0 ]
  [ "$output" == "true" ]
  [[ "$stderr" == *"Using MACOSBS__RUN_AWS_CLI=true"* ]] || false
}

@test "MACOSBS__RUN_ALL answers the prompt of a module without its own override" {
  export MACOSBS__RUN_ALL=false
  run --separate-stderr should_run_module gh < /dev/null
  [ "$output" == "false" ]
}

@test "a module's own override wins over MACOSBS__RUN_ALL" {
  export MACOSBS__RUN_ALL=true
  export MACOSBS__RUN_XCODE=false
  run --separate-stderr should_run_module xcode < /dev/null
  [ "$output" == "false" ]
  run --separate-stderr should_run_module gh < /dev/null
  [ "$output" == "true" ]
}

@test "an override that is not true or false fails" {
  export MACOSBS__RUN_ALL=yes
  run --separate-stderr should_run_module gh < /dev/null
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"MACOSBS__RUN_ALL must be true or false, not 'yes'"* ]] || false
}

@test "without an override it asks, and only y runs the module" {
  run --separate-stderr should_run_module gh <<< "y"
  [ "$output" == "true" ]
  [[ "$stderr" == *"Do you want to run this module? (y/N)"* ]] || false
  run --separate-stderr should_run_module gh <<< "n"
  [ "$output" == "false" ]
  run --separate-stderr should_run_module gh < /dev/null
  [ "$status" -eq 0 ]
  [ "$output" == "false" ]
}

# run_module

@test "run_module runs a module and records that it ran" {
  fake_module sample 'echo "sample installed"'
  export MACOSBS__RUN_SAMPLE=true
  run run_module sample < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"Do something"* ]] || false
  [[ "$output" == *"sample installed"* ]] || false
  [ "$(cat "$STATE_PATH/.macosbs-mutex--sample")" == "ran" ]
}

@test "run_module records an opted-out module without running it" {
  fake_module sample 'echo "sample installed"'
  export MACOSBS__RUN_SAMPLE=false
  run run_module sample < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" != *"sample installed"* ]] || false
  [ "$(cat "$STATE_PATH/.macosbs-mutex--sample")" == "opted-out" ]
}

@test "run_module skips a module that has a mutex file" {
  fake_module sample 'echo "sample installed"'
  export MACOSBS__RUN_SAMPLE=true
  touch "$STATE_PATH/.macosbs-mutex--sample"
  run run_module sample < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"has already been run"* ]] || false
  [[ "$output" != *"sample installed"* ]] || false
}

@test "a failing command stops the module and the bootstrap, and writes no mutex" {
  fake_module sample 'false
echo "after the failure"'
  export MACOSBS__RUN_SAMPLE=true
  run run_module sample < /dev/null
  [ "$status" -eq 1 ]
  [[ "$output" != *"after the failure"* ]] || false
  [[ "$output" == *"The module sample failed"* ]] || false
  [ ! -e "$STATE_PATH/.macosbs-mutex--sample" ]
}

@test "a failure inside a pipeline stops the module" {
  fake_module sample 'false | cat
echo "after the failure"'
  export MACOSBS__RUN_SAMPLE=true
  run run_module sample < /dev/null
  [ "$status" -eq 1 ]
  [[ "$output" != *"after the failure"* ]] || false
}

@test "a module that fails on an invalid prompt override stops the bootstrap" {
  fake_module sample 'local answer
answer=$(confirm "SAMPLE_QUESTION" "Do it?")
echo "answer: $answer"'
  export MACOSBS__RUN_SAMPLE=true
  export MACOSBS__SAMPLE_QUESTION=maybe
  run run_module sample < /dev/null
  [ "$status" -eq 1 ]
  [[ "$output" != *"answer:"* ]] || false
}

@test "an invalid run override stops the bootstrap before the module runs" {
  fake_module sample 'echo "sample installed"'
  export MACOSBS__RUN_SAMPLE=sure
  # bats runs a function without errexit, but the bootstrap runs with it, so this runs in a new shell.
  run bash -c 'set -e; . "$1"; SCRIPT_PATH="$2"; STATE_PATH="$3"; run_module sample' bash \
    "$REPO_PATH/bootstrap.sh" "$SCRIPT_PATH" "$STATE_PATH" < /dev/null
  [ "$status" -ne 0 ]
  [[ "$output" != *"sample installed"* ]] || false
  [ ! -e "$STATE_PATH/.macosbs-mutex--sample" ]
}

# load_environment

@test "load_environment loads and exports the variables of MACOSBS__ENV_FILE" {
  cat > "$BATS_TEST_TMPDIR/test.env" <<'ENV'
# A comment
MACOSBS__RUN_ALL=false
MACOSBS__DOTFILES_BASE_PATH="$HOME/dotfiles with spaces"
ENV
  export MACOSBS__ENV_FILE="$BATS_TEST_TMPDIR/test.env"
  load_environment > /dev/null
  [ "$MACOSBS__RUN_ALL" == "false" ]
  [ "$MACOSBS__DOTFILES_BASE_PATH" == "$HOME/dotfiles with spaces" ]
  run bash -c 'echo "$MACOSBS__RUN_ALL"'
  [ "$output" == "false" ]
}

@test "a variable that is already set in the environment wins over the env file" {
  cat > "$BATS_TEST_TMPDIR/test.env" <<'ENV'
MACOSBS__RUN_XCODE=false
MACOSBS__RUN_ALL=false
ENV
  export MACOSBS__ENV_FILE="$BATS_TEST_TMPDIR/test.env"
  export MACOSBS__RUN_XCODE=true
  load_environment > /dev/null
  [ "$MACOSBS__RUN_XCODE" == "true" ]
  [ "$MACOSBS__RUN_ALL" == "false" ]
  run bash -c 'echo "$MACOSBS__RUN_XCODE $MACOSBS__RUN_ALL"'
  [ "$output" == "true false" ]
}

@test "a variable that is set to an empty value in the environment wins over the env file" {
  echo "MACOSBS__RUN_XCODE=true" > "$BATS_TEST_TMPDIR/test.env"
  export MACOSBS__ENV_FILE="$BATS_TEST_TMPDIR/test.env"
  export MACOSBS__RUN_XCODE=
  load_environment > /dev/null
  [ -z "$MACOSBS__RUN_XCODE" ]
}

@test "load_environment loads .macos-bootstrap.env from the repository by default" {
  SCRIPT_PATH="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$SCRIPT_PATH"
  echo "MACOSBS__RUN_GH=true" > "$SCRIPT_PATH/.macos-bootstrap.env"
  load_environment > /dev/null
  [ "$MACOSBS__RUN_GH" == "true" ]
}

@test "load_environment does nothing without an env file" {
  SCRIPT_PATH="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$SCRIPT_PATH"
  run load_environment
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "load_environment fails when MACOSBS__ENV_FILE names a missing file" {
  export MACOSBS__ENV_FILE="$BATS_TEST_TMPDIR/missing.env"
  run --separate-stderr load_environment
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"does not exist"* ]] || false
}

# init_dotfiles

@test "MACOSBS__DOTFILES_BASE_PATH sets the dotfiles path without a prompt" {
  export MACOSBS__DOTFILES_BASE_PATH="/tmp/dotfiles"
  init_dotfiles < /dev/null > /dev/null
  [ "$DOTFILES_BASE_PATH" == "/tmp/dotfiles" ]
}

@test "MACOSBS__USE_ICLOUD_DOTFILES chooses iCloud Drive or the home directory" {
  export MACOSBS__USE_ICLOUD_DOTFILES=true
  init_dotfiles < /dev/null > /dev/null
  [ "$DOTFILES_BASE_PATH" == "$HOME/Library/Mobile Documents/com~apple~CloudDocs" ]
  export MACOSBS__USE_ICLOUD_DOTFILES=false
  init_dotfiles < /dev/null > /dev/null
  [ "$DOTFILES_BASE_PATH" == "$HOME" ]
}

@test "the dotfiles prompt defaults to the home directory" {
  init_dotfiles < /dev/null > /dev/null
  [ "$DOTFILES_BASE_PATH" == "$HOME" ]
}

@test "an invalid MACOSBS__USE_ICLOUD_DOTFILES fails" {
  export MACOSBS__USE_ICLOUD_DOTFILES=maybe
  run --separate-stderr init_dotfiles < /dev/null
  [ "$status" -eq 1 ]
}

# configure_homebrew

@test "the bootstrap turns off Homebrew's ask mode unless MACOSBS__HOMEBREW_ASK is true" {
  unset HOMEBREW_NO_ASK
  configure_homebrew
  [ "$HOMEBREW_NO_ASK" == "1" ]
  unset HOMEBREW_NO_ASK
  export MACOSBS__HOMEBREW_ASK=true
  configure_homebrew
  [ -z "$HOMEBREW_NO_ASK" ]
}

# The whole sequence

@test "with every module opted out, the bootstrap runs without input and records every module" {
  run bash -c 'MACOSBS__RUN_ALL=false MACOSBS__USE_ICLOUD_DOTFILES=false "$1"' bash "$REPO_PATH/bootstrap.sh" \
    < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"Completed bootstrap sequence."* ]] || false
  [[ "$output" != *"(y/N)"* ]] || false
  local modules
  modules=$(sed -nE 's/^[[:space:]]*run_module "([^"]+)".*/\1/p' "$REPO_PATH/bootstrap.sh")
  local module
  for module in $modules; do
    [ "$(cat "$HOME/.macos-bootstrap/.macosbs-mutex--$module")" == "opted-out" ]
  done
}

@test "MACOSBS__STATE_PATH from the env file sets where the mutex files go" {
  cat > "$BATS_TEST_TMPDIR/test.env" <<ENV
MACOSBS__RUN_ALL=false
MACOSBS__USE_ICLOUD_DOTFILES=false
MACOSBS__STATE_PATH="$BATS_TEST_TMPDIR/state from file"
ENV
  run bash -c 'MACOSBS__ENV_FILE="$2" "$1"' bash "$REPO_PATH/bootstrap.sh" "$BATS_TEST_TMPDIR/test.env" < /dev/null
  [ "$status" -eq 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/state from file/.macosbs-mutex--homebrew")" == "opted-out" ]
  [ ! -e "$HOME/.macos-bootstrap" ]
}

@test "MACOSBS__STATE_PATH in the environment wins over the env file" {
  cat > "$BATS_TEST_TMPDIR/test.env" <<ENV
MACOSBS__RUN_ALL=false
MACOSBS__USE_ICLOUD_DOTFILES=false
MACOSBS__STATE_PATH="$BATS_TEST_TMPDIR/state from file"
ENV
  run bash -c 'MACOSBS__STATE_PATH="$3" MACOSBS__ENV_FILE="$2" "$1"' bash "$REPO_PATH/bootstrap.sh" \
    "$BATS_TEST_TMPDIR/test.env" "$BATS_TEST_TMPDIR/state from env" < /dev/null
  [ "$status" -eq 0 ]
  [ -f "$BATS_TEST_TMPDIR/state from env/.macosbs-mutex--homebrew" ]
  [ ! -e "$BATS_TEST_TMPDIR/state from file" ]
}

@test "MACOSBS__RUN_SHELL_UTILS in the environment wins over the env file in a whole run" {
  cat > "$BATS_TEST_TMPDIR/test.env" <<'ENV'
MACOSBS__RUN_ALL=false
MACOSBS__USE_ICLOUD_DOTFILES=false
MACOSBS__RUN_SHELL_UTILS=true
ENV
  run bash -c 'MACOSBS__RUN_SHELL_UTILS=false MACOSBS__ENV_FILE="$2" "$1"' bash "$REPO_PATH/bootstrap.sh" \
    "$BATS_TEST_TMPDIR/test.env" < /dev/null
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/.macos-bootstrap/.macosbs-mutex--shell-utils")" == "opted-out" ]
}

@test "every module directory is in the bootstrap sequence" {
  local module
  for module_path in "$REPO_PATH"/modules/*/; do
    module="$(basename "$module_path")"
    [ "$module" == "@utils" ] && continue
    grep -q "run_module \"$module\"" "$REPO_PATH/bootstrap.sh" || { echo "$module is not run"; return 1; }
  done
}
