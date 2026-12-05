#!/usr/bin/env bats
# Each test runs in its own subshell, so exports in a test do not leak (SC2030, SC2031). Single quotes hold code for
# stubs and fake modules (SC2016).
# shellcheck disable=SC2016,SC2030,SC2031

load test_helper

# The brew doctor check of test/e2e/verify.sh, with a brew stub. The environment had wget before the run; the run
# installed the terraform module's packages and python@3.14.
function setup() {
  common_setup
  # shellcheck source=../e2e/verify.sh
  . "$REPO_PATH/test/e2e/verify.sh"
  BASELINE_PATH="$BATS_TEST_TMPDIR/baseline"
  mkdir -p "$BASELINE_PATH"
  echo "wget" > "$BASELINE_PATH/formulae.txt"
  : > "$BASELINE_PATH/casks.txt"
  echo "homebrew/core" > "$BASELINE_PATH/taps.txt"
  RAN_MODULES=(terraform)
  export DOCTOR_OUTPUT="$BATS_TEST_TMPDIR/doctor.txt"
  stub brew 'case "$1 $2" in
  "list --formula") printf "wget\ntfsec\npython@3.14\n" ;;
  "list --cask") ;;
  "tap ") printf "homebrew/core\nterraform-linters/tap\n" ;;
  "doctor ") cat "$DOCTOR_OUTPUT"; [ -s "$DOCTOR_OUTPUT" ] && exit 1 ;;
esac
exit 0'
}

@test "passes when brew doctor has no warnings" {
  echo "Your system is ready to brew." > "$DOCTOR_OUTPUT"
  verify_brew_doctor
  [ "$FAILURES" -eq 0 ]
}

@test "fails on a warning that names a formula the run installed" {
  cat > "$DOCTOR_OUTPUT" <<'DOCTOR'
Warning: Some installed formulae are deprecated or disabled.
You should find replacements for the following formulae:
  tfsec
DOCTOR
  run verify_brew_doctor
  [[ "$output" == *"FAIL  brew doctor warns about what the modules installed: tfsec"* ]] || false
}

@test "fails on an unlinked keg that the run installed as a dependency" {
  cat > "$DOCTOR_OUTPUT" <<'DOCTOR'
Warning: You have unlinked kegs in your Cellar.
Leaving kegs unlinked can lead to build-trouble and cause formulae that depend on
those kegs to fail to run properly once built. Run `brew link` on these:
  python@3.14
DOCTOR
  run verify_brew_doctor
  [[ "$output" == *"FAIL  brew doctor warns about what the modules installed: python@3.14"* ]] || false
}

@test "fails on a warning that names a tap the run added" {
  cat > "$DOCTOR_OUTPUT" <<'DOCTOR'
Warning: Some taps are not trusted:
  terraform-linters/tap
DOCTOR
  run verify_brew_doctor
  [[ "$output" == *"FAIL  brew doctor warns about what the modules installed:"*"terraform-linters/tap"* ]] || false
}

@test "only notes a warning about a package of the environment" {
  cat > "$DOCTOR_OUTPUT" <<'DOCTOR'
Warning: Some installed formulae are deprecated or disabled.
You should find replacements for the following formulae:
  wget
Warning: Root certificates in /etc/ssl/cert.pem can trust compromised CAs.
DOCTOR
  run verify_brew_doctor
  [[ "$output" != *"FAIL"* ]] || false
  [[ "$output" == *"note  brew doctor warns about the environment"*"wget"* ]] || false
  [[ "$output" == *"Root certificates"* ]] || false
}

@test "does not take a longer name for a name the run installed" {
  cat > "$DOCTOR_OUTPUT" <<'DOCTOR'
Warning: Some installed formulae are deprecated or disabled.
  tfsec-legacy
  python@3.14-old
DOCTOR
  run verify_brew_doctor
  [[ "$output" != *"FAIL"* ]] || false
}

@test "reads warnings in colored output" {
  printf '\033[33mWarning:\033[0m Some installed formulae are deprecated or disabled.\n  tfsec\n' > "$DOCTOR_OUTPUT"
  run verify_brew_doctor
  [[ "$output" == *"FAIL  brew doctor warns about what the modules installed: tfsec"* ]] || false
}

@test "fails on output that it cannot read" {
  echo "Something unexpected." > "$DOCTOR_OUTPUT"
  run verify_brew_doctor
  [[ "$output" == *"FAIL  brew doctor printed output that has no warnings in it"* ]] || false
}

@test "reads warnings that Homebrew prints as GitHub Actions workflow commands" {
  cat > "$DOCTOR_OUTPUT" <<'DOCTOR'
Please note that these warnings are just used to help the Homebrew maintainers
with debugging if you file an issue.

::warning::Some installed formulae are deprecated or disabled.%0AYou should find replacements for the following formulae:%0A%0A  wget

::warning::Some installed formulae are deprecated or disabled.%0AYou should find replacements for the following formulae:%0A%0A  tfsec
DOCTOR
  run verify_brew_doctor
  [[ "$output" == *"note  brew doctor warns about the environment"* ]] || false
  [[ "$output" == *"FAIL  brew doctor warns about what the modules installed: tfsec"* ]] || false
  [[ "$output" != *"%0A"* ]] || false
}
