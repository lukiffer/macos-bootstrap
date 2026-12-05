#!/usr/bin/env bats
# Each test runs in its own subshell, so exports in a test do not leak (SC2030, SC2031). Single quotes hold code for
# stubs and fake modules (SC2016).
# shellcheck disable=SC2016,SC2030,SC2031

load test_helper

# A fake web for curl: a URL answers with the file at $FAKE_WEB/<URL without https://>, or with HTTP 404 when there is
# no such file. The host "unreachable.invalid" fails like a network error.
function setup() {
  common_setup
  export FAKE_WEB="$BATS_TEST_TMPDIR/web"
  mkdir -p "$FAKE_WEB"
  stub curl 'output=""
url=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --output) output="$2"; shift ;;
    --write-out|--retry) shift ;;
    -*) ;;
    *) url="$1" ;;
  esac
  shift
done
if [ "$FAKE_WEB_DOWN" == "true" ]; then
  echo "curl: (6) Could not resolve host" >&2
  printf "000"
  exit 6
fi
file="$FAKE_WEB/${url#https://}"
if [ -f "$file" ]; then
  cp "$file" "$output"
  printf "200"
else
  echo "404: Not Found" > "$output"
  printf "404"
fi'
  MODULES_PATH="$BATS_TEST_TMPDIR/modules"
  mkdir -p "$MODULES_PATH/@utils"
  # The helpers' own definitions must not count as installs.
  cp "$REPO_PATH/modules/@utils/utils.sh" "$MODULES_PATH/@utils/install.sh"
}

# Usage: module <name> <lines of install()>
function module() {
  mkdir -p "$MODULES_PATH/$1"
  printf 'function install() {\n%s\n}\n' "$2" > "$MODULES_PATH/$1/install.sh"
}

# Usage: web <path after https://> <content>
function web() {
  mkdir -p "$(dirname "$FAKE_WEB/$1")"
  echo "$2" > "$FAKE_WEB/$1"
}

API="formulae.brew.sh/api"

function check_packages() {
  run bash "$REPO_PATH/test/homebrew/check-packages.sh" "$MODULES_PATH"
}

@test "passes for current formulae and casks" {
  module tools '  install_homebrew_package "jq"
  install_homebrew_cask "raycast"'
  web "$API/formula/jq.json" '{"name": "jq", "deprecated": false, "disabled": false}'
  web "$API/cask/raycast.json" '{"token": "raycast", "deprecated": false, "disabled": false}'
  check_packages
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok    formula  jq"* ]] || false
  [[ "$output" == *"ok    cask     raycast"* ]] || false
  [[ "$output" == *"0 failures"* ]] || false
}

@test "fails on a deprecated formula and names the reason and replacement" {
  module tools '  install_homebrew_package "tfsec"'
  web "$API/formula/tfsec.json" '{"name": "tfsec", "deprecated": true, "deprecation_reason": "repo_archived",
    "deprecation_replacement_formula": "trivy", "disabled": false}'
  check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL  formula  tfsec"*"is deprecated: repo_archived; use trivy"* ]] || false
}

@test "fails on a disabled cask" {
  module apps '  install_homebrew_cask "old-app"'
  web "$API/cask/old-app.json" '{"token": "old-app", "deprecated": true, "disabled": true, "disable_reason": "fails_gatekeeper_check"}'
  check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL  cask     old-app"*"is disabled: fails_gatekeeper_check"* ]] || false
}

@test "warns about a package that will be deprecated" {
  module tools '  install_homebrew_package "soon"'
  web "$API/formula/soon.json" '{"name": "soon", "deprecated": false, "disabled": false, "deprecation_date": "2099-01-01"}'
  check_packages
  [ "$status" -eq 0 ]
  [[ "$output" == *"WARN  formula  soon"*"2099-01-01"* ]] || false
}

@test "fails on a renamed formula and names the new name" {
  module tools '  install_homebrew_package "old-name"'
  web "$API/formula.json" '[{"name": "new-name", "oldnames": ["old-name"], "aliases": []}]'
  check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL  formula  old-name"*"is renamed to new-name"* ]] || false
}

@test "fails on a formula alias and names the formula" {
  module tools '  install_homebrew_package "kubectl"'
  web "$API/formula.json" '[{"name": "kubernetes-cli", "oldnames": [], "aliases": ["kubectl"]}]'
  check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL  formula  kubectl"*"is an alias of kubernetes-cli"* ]] || false
}

@test "fails on a renamed cask and names the new token" {
  module cloud '  install_homebrew_cask "google-cloud-sdk"'
  web "$API/cask.json" '[{"token": "gcloud-cli", "old_tokens": ["google-cloud-sdk"]}]'
  check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL  cask     google-cloud-sdk"*"is renamed to gcloud-cli"* ]] || false
}

@test "fails on a formula name that is a cask" {
  module cloud '  install_homebrew_package "azure-cli"'
  web "$API/formula.json" '[]'
  web "$API/cask/azure-cli.json" '{"token": "azure-cli"}'
  check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL  formula  azure-cli"*"is a cask, not a formula"* ]] || false
}

@test "fails on a cask name that is a formula" {
  module tools '  install_homebrew_cask "jq"'
  web "$API/cask.json" '[]'
  web "$API/formula/jq.json" '{"name": "jq"}'
  check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL  cask     jq"*"is a formula, not a cask"* ]] || false
}

@test "fails on a package that is not in Homebrew" {
  module tools '  install_homebrew_package "nothing"'
  web "$API/formula.json" '[]'
  check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL  formula  nothing"*"is not in Homebrew"* ]] || false
}

@test "fails, instead of reporting a missing package, when the network is down" {
  module tools '  install_homebrew_package "jq"'
  export FAKE_WEB_DOWN=true
  check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL  formula  jq"*"could not be checked"* ]] || false
}

@test "fails on a tap package installed without the tap helper" {
  module packer '  install_homebrew_package "hashicorp/tap/packer"'
  check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"is from a tap; install it with install_homebrew_tap_package"* ]] || false
}

@test "fails on raw brew install, brew tap, and brew trust in a module" {
  module raw '  brew install --cask iterm2
  brew tap some/tap
  if true; then brew trust --formula some/tap/thing; fi'
  check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"(raw line 2) runs brew install itself"* ]] || false
  [[ "$output" == *"(raw line 3) runs brew tap itself"* ]] || false
  [[ "$output" == *"(raw line 4) runs brew trust itself"* ]] || false
}

@test "ignores brew commands in comments and descriptions, and other brew commands" {
  module homebrew '  # brew install is what the helpers run
  echo "   Install from the hashicorp/tap Homebrew tap with brew install"
  brew update
  brew upgrade'
  check_packages
  [ "$status" -eq 0 ]
}

@test "fails on a helper argument that is not a literal name" {
  module tools '  install_homebrew_package "$package"'
  check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"is not a literal name"* ]] || false
}

@test "passes for a tap formula in the tap's repository" {
  module packer '  install_homebrew_tap_package "formula" "hashicorp/tap" "packer"'
  web "raw.githubusercontent.com/hashicorp/homebrew-tap/HEAD/Formula/packer.rb" 'class Packer < Formula
  depends_on :macos
end'
  check_packages
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok    formula  hashicorp/tap/packer"* ]] || false
}

@test "finds a tap cask in a letter directory" {
  module lint '  install_homebrew_tap_package "cask" "terraform-linters/tap" "tflint"'
  web "raw.githubusercontent.com/terraform-linters/homebrew-tap/HEAD/Casks/t/tflint.rb" 'cask "tflint" do
end'
  check_packages
  [ "$status" -eq 0 ]
}

@test "fails on a tap package that is not in the tap" {
  module packer '  install_homebrew_tap_package "formula" "hashicorp/tap" "packr"'
  check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"is not in the tap's repository"* ]] || false
}

@test "fails on a tap package that moved to another tap" {
  module tart '  install_homebrew_tap_package "formula" "cirruslabs/cli" "tart"'
  web "raw.githubusercontent.com/cirruslabs/homebrew-cli/HEAD/tap_migrations.json" '{"tart": "openai/tools"}'
  check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"has moved to openai/tools"* ]] || false
}

@test "fails on a tap package that depends on another tap package" {
  module tart '  install_homebrew_tap_package "formula" "openai/tools" "tart"'
  web "raw.githubusercontent.com/openai/homebrew-tools/HEAD/Formula/tart.rb" 'class Tart < Formula
  depends_on "openai/tools/softnet"
end'
  check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"depends on packages from taps"*"openai/tools/softnet"* ]] || false
}

@test "fails on a deprecated tap package" {
  module packer '  install_homebrew_tap_package "formula" "hashicorp/tap" "packer"'
  web "raw.githubusercontent.com/hashicorp/homebrew-tap/HEAD/Formula/packer.rb" 'class Packer < Formula
  deprecate! date: "2024-01-01", because: :unmaintained
end'
  check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"is deprecated in Formula/packer.rb"* ]] || false
}

@test "fails on a tap helper call with a wrong kind or an official tap" {
  module bad '  install_homebrew_tap_package "keg" "some/tap" "thing"
  install_homebrew_tap_package "formula" "homebrew/core" "jq"'
  check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"it must be formula or cask"* ]] || false
  [[ "$output" == *"is in an official tap"* ]] || false
}
