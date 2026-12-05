#!/usr/bin/env bats
# Each test runs in its own subshell, so exports in a test do not leak (SC2030, SC2031). Single quotes hold code for
# stubs and fake modules (SC2016).
# shellcheck disable=SC2016,SC2030,SC2031

load test_helper

function setup() {
  common_setup
  stub sudo
  stub softwareupdate 'if [ "$1" == "--list" ]; then
  echo "Software Update Tool"
  echo "* Label: Command Line Tools for Xcode-27.2"
  echo "	Title: Command Line Tools for Xcode, Version: 27.2"
fi'
  stub xcode-select 'exit 0'
  # git clone creates a repository whose bootstrap.sh reports that it ran.
  stub git 'if [ "$1" == "clone" ]; then
  mkdir -p "$3/.git"
  printf "#!/usr/bin/env bash\necho \"bootstrap ran in \$(pwd)\"\n" > "$3/bootstrap.sh"
  chmod +x "$3/bootstrap.sh"
fi'
}

function load_init() {
  # shellcheck source=../../init.sh
  . "$REPO_PATH/init.sh"
}

@test "sourcing init.sh runs nothing" {
  run bash -c '. "$1"; echo sourced' bash "$REPO_PATH/init.sh"
  [ "$status" -eq 0 ]
  [ "$output" == "sourced" ]
  [ -z "$(stub_calls)" ]
}

@test "install_updates installs every macOS update" {
  load_init
  run install_updates
  [ "$status" -eq 0 ]
  [ "$(stub_calls)" == "sudo softwareupdate --install --all" ]
}

@test "MACOSBS__SKIP_UPDATES=true skips the macOS updates" {
  export MACOSBS__SKIP_UPDATES=true
  load_init
  run install_updates
  [ "$status" -eq 0 ]
  [[ "$output" == *"Skipping macOS updates"* ]] || false
  [ -z "$(stub_calls)" ]
}

@test "install_command_line_tools does nothing when they are installed" {
  load_init
  run install_command_line_tools
  [ "$status" -eq 0 ]
  [ "$(stub_calls)" == "xcode-select --print-path" ]
}

@test "install_command_line_tools installs the product that Software Update lists" {
  stub xcode-select 'exit 2'
  load_init
  run install_command_line_tools
  [ "$status" -eq 0 ]
  grep -qx "sudo softwareupdate --install Command Line Tools for Xcode-27.2 --verbose" "$STUB_LOG"
}

@test "install_command_line_tools fails when Software Update does not list them" {
  stub xcode-select 'exit 2'
  stub softwareupdate 'echo "No new software available."'
  load_init
  run --separate-stderr install_command_line_tools
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"does not list the Command Line Tools"* ]] || false
  run grep -q "^sudo" "$STUB_LOG"
  [ "$status" -eq 1 ]
}

@test "clone_repository clones main from GitHub to ~/.macos-bootstrap by default" {
  load_init
  run clone_repository
  [ "$status" -eq 0 ]
  [ "$(stub_calls)" == "git clone https://github.com/lukiffer/macos-bootstrap.git $HOME/.macos-bootstrap
git -C $HOME/.macos-bootstrap checkout main" ]
}

@test "the repository URL, ref, and path come from the environment" {
  export MACOSBS__REPOSITORY_URL="file:///tmp/fork"
  export MACOSBS__REPOSITORY_REF="feature/branch"
  export MACOSBS__REPOSITORY_PATH="$BATS_TEST_TMPDIR/clone"
  load_init
  run clone_repository
  [ "$status" -eq 0 ]
  [ "$(stub_calls)" == "git clone file:///tmp/fork $BATS_TEST_TMPDIR/clone
git -C $BATS_TEST_TMPDIR/clone checkout feature/branch" ]
}

@test "an existing clone is used as it is" {
  export MACOSBS__REPOSITORY_PATH="$BATS_TEST_TMPDIR/clone"
  mkdir -p "$MACOSBS__REPOSITORY_PATH/.git"
  load_init
  run clone_repository
  [ "$status" -eq 0 ]
  [[ "$output" == *"already exists"* ]] || false
  [ -z "$(stub_calls)" ]
}

@test "a failed clone stops init.sh" {
  stub git 'exit 128'
  export MACOSBS__SKIP_UPDATES=true
  run bash "$REPO_PATH/init.sh"
  [ "$status" -eq 128 ]
  [[ "$output" != *"bootstrap ran"* ]] || false
}

@test "init.sh clones a local repository at a ref with the real git" {
  rm "$STUB_PATH/git"
  local -r ref="$(git -C "$REPO_PATH" rev-parse HEAD)"
  export MACOSBS__REPOSITORY_URL="$REPO_PATH"
  export MACOSBS__REPOSITORY_REF="$ref"
  export MACOSBS__REPOSITORY_PATH="$BATS_TEST_TMPDIR/clone"
  load_init
  run clone_repository
  [ "$status" -eq 0 ]
  [ "$(git -C "$MACOSBS__REPOSITORY_PATH" rev-parse HEAD)" == "$ref" ]
  [ -x "$MACOSBS__REPOSITORY_PATH/bootstrap.sh" ]
}

@test "bash -c with the script's text runs every step, then bootstrap.sh in the clone" {
  export MACOSBS__SKIP_UPDATES=true
  export MACOSBS__REPOSITORY_PATH="$BATS_TEST_TMPDIR/clone"
  run bash -c "$(cat "$REPO_PATH/init.sh")"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Skipping macOS updates"* ]] || false
  [[ "$output" == *"Command Line Tools are already installed"* ]] || false
  [[ "$output" == *"bootstrap ran in $BATS_TEST_TMPDIR/clone"* ]] || false
}
