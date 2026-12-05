#!/usr/bin/env bats
# Each test runs in its own subshell, so exports in a test do not leak (SC2030, SC2031). Single quotes hold code for
# stubs and fake modules (SC2016).
# shellcheck disable=SC2016,SC2030,SC2031

load test_helper

function setup() {
  common_setup
  # shellcheck source=../../modules/@utils/utils.sh
  . "$REPO_PATH/modules/@utils/utils.sh"
}

# confirm

@test "confirm prints true when the override is true, without a prompt" {
  export MACOSBS__SOME_QUESTION=true
  run --separate-stderr confirm SOME_QUESTION "Do it?" < /dev/null
  [ "$status" -eq 0 ]
  [ "$output" == "true" ]
  [ -z "$stderr" ]
}

@test "confirm prints false when the override is false" {
  export MACOSBS__SOME_QUESTION=false
  run --separate-stderr confirm SOME_QUESTION "Do it?" < /dev/null
  [ "$status" -eq 0 ]
  [ "$output" == "false" ]
}

@test "confirm fails on an override that is not true or false" {
  export MACOSBS__SOME_QUESTION=yes
  run --separate-stderr confirm SOME_QUESTION "Do it?" < /dev/null
  [ "$status" -eq 1 ]
  [ -z "$output" ]
  [[ "$stderr" == *"MACOSBS__SOME_QUESTION must be true or false"* ]] || false
}

@test "confirm asks without an override and prints true for y" {
  run --separate-stderr confirm SOME_QUESTION "Do it?" <<< "y"
  [ "$status" -eq 0 ]
  [ "$output" == "true" ]
  [[ "$stderr" == *"Do it? (y/N)"* ]] || false
}

@test "confirm asks without an override and prints false for any other answer" {
  run --separate-stderr confirm SOME_QUESTION "Do it?" <<< "yes"
  [ "$output" == "false" ]
  run --separate-stderr confirm SOME_QUESTION "Do it?" <<< ""
  [ "$output" == "false" ]
}

# choose

function choose_runtime() {
  choose RUNTIME "Which runtime?" none "colima:Colima" "docker-desktop:Docker Desktop" "none:None"
}

@test "choose prints the override when it is an option, without a prompt" {
  export MACOSBS__RUNTIME=docker-desktop
  run --separate-stderr choose_runtime < /dev/null
  [ "$status" -eq 0 ]
  [ "$output" == "docker-desktop" ]
  [ -z "$stderr" ]
}

@test "choose fails when the override is not an option" {
  export MACOSBS__RUNTIME=podman
  run --separate-stderr choose_runtime < /dev/null
  [ "$status" -eq 1 ]
  [ -z "$output" ]
  [[ "$stderr" == *"MACOSBS__RUNTIME must be one of: colima docker-desktop none"* ]] || false
}

@test "choose lists the options and prints the one whose number is the answer" {
  run --separate-stderr choose_runtime <<< "1"
  [ "$status" -eq 0 ]
  [ "$output" == "colima" ]
  [[ "$stderr" == *"Which runtime?"* ]] || false
  [[ "$stderr" == *"1) Colima"* ]] || false
  [[ "$stderr" == *"3) None (default)"* ]] || false
}

@test "choose prints the default for an empty answer, a number out of range, or text" {
  local answer
  for answer in "" "0" "4" "colima"; do
    run --separate-stderr choose_runtime <<< "$answer"
    [ "$status" -eq 0 ]
    [ "$output" == "none" ]
  done
}

# install helpers

@test "install_homebrew_package installs a formula" {
  stub brew
  run install_homebrew_package jq
  [ "$status" -eq 0 ]
  [ "$(stub_calls)" == "brew install --formula jq" ]
}

@test "install_homebrew_cask installs a cask" {
  stub brew
  run install_homebrew_cask raycast
  [ "$status" -eq 0 ]
  [ "$(stub_calls)" == "brew install --cask raycast" ]
}

@test "install_homebrew_tap_package taps the tap, trusts only the package, and installs it" {
  stub brew
  run install_homebrew_tap_package cask terraform-linters/tap tflint
  [ "$status" -eq 0 ]
  [ "$(stub_calls)" == "brew tap terraform-linters/tap
brew trust --cask terraform-linters/tap/tflint
brew install --cask terraform-linters/tap/tflint" ]
}

@test "install_homebrew_tap_package stops when the trust step fails" {
  stub brew 'if [ "$1" == "trust" ]; then exit 1; fi'
  run bash -c 'set -e; . "$1"; install_homebrew_tap_package formula hashicorp/tap packer' bash \
    "$REPO_PATH/modules/@utils/utils.sh"
  [ "$status" -eq 1 ]
  [ "$(stub_calls)" == "brew tap hashicorp/tap
brew trust --formula hashicorp/tap/packer" ]
}

@test "the install helpers fail when brew fails" {
  stub brew 'exit 1'
  run bash -c 'set -e; . "$1"; install_homebrew_package jq; echo after' bash "$REPO_PATH/modules/@utils/utils.sh"
  [ "$status" -eq 1 ]
  [[ "$output" != *after* ]] || false
}

# link_dotfile

@test "link_dotfile links a dotfile from the dotfiles directory" {
  export DOTFILES_BASE_PATH="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$DOTFILES_BASE_PATH"
  echo "synced" > "$DOTFILES_BASE_PATH/.zshrc"
  run link_dotfile .zshrc
  [ "$status" -eq 0 ]
  [ "$(readlink "$HOME/.zshrc")" == "$DOTFILES_BASE_PATH/.zshrc" ]
}

@test "link_dotfile moves an existing file aside" {
  export DOTFILES_BASE_PATH="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$DOTFILES_BASE_PATH"
  echo "synced" > "$DOTFILES_BASE_PATH/.gitconfig"
  echo "local" > "$HOME/.gitconfig"
  run link_dotfile .gitconfig
  [ "$status" -eq 0 ]
  [ "$(readlink "$HOME/.gitconfig")" == "$DOTFILES_BASE_PATH/.gitconfig" ]
  [ "$(cat "$HOME"/.gitconfig.macosbs-backup-*)" == "local" ]
}

@test "link_dotfile creates the parent directory of a nested path" {
  export DOTFILES_BASE_PATH="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$DOTFILES_BASE_PATH/.gnupg/crls.d"
  run link_dotfile .gnupg/crls.d
  [ "$status" -eq 0 ]
  [ "$(readlink "$HOME/.gnupg/crls.d")" == "$DOTFILES_BASE_PATH/.gnupg/crls.d" ]
}

@test "link_dotfile does nothing when the dotfiles directory is the home directory" {
  export DOTFILES_BASE_PATH="$HOME"
  echo "local" > "$HOME/.zshrc"
  run link_dotfile .zshrc
  [ "$status" -eq 0 ]
  [ ! -L "$HOME/.zshrc" ]
  [ "$(cat "$HOME/.zshrc")" == "local" ]
}

@test "link_dotfile warns and links nothing when the dotfiles directory lacks the file" {
  export DOTFILES_BASE_PATH="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$DOTFILES_BASE_PATH"
  echo "local" > "$HOME/.p10k.zsh"
  run --separate-stderr link_dotfile .p10k.zsh
  [ "$status" -eq 0 ]
  [[ "$stderr" == *"does not exist"* ]] || false
  [ "$(cat "$HOME/.p10k.zsh")" == "local" ]
}

@test "link_dotfile leaves a link that is already in place" {
  export DOTFILES_BASE_PATH="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$DOTFILES_BASE_PATH/.ssh"
  ln -s "$DOTFILES_BASE_PATH/.ssh" "$HOME/.ssh"
  run link_dotfile .ssh
  [ "$status" -eq 0 ]
  [[ "$output" == *"already links"* ]] || false
  [ -z "$(ls -d "$HOME"/.ssh.macosbs-backup-* 2>/dev/null)" ]
}
