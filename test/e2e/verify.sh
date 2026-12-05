#!/usr/bin/env bash
# Single quotes in this file hold commands for another shell (SC2016); sed indents output (SC2001).
# shellcheck disable=SC2016,SC2001
#
# Verifies the end state of an end-to-end bootstrap run: every module that the profile runs has run, each one's result
# is in place, every Homebrew package that the modules install is installed, and `brew doctor` has no warning about
# what the modules installed.
#
# Usage: verify.sh --env-file <file> [--state-path <directory>] [--baseline <directory>]
#
#   --env-file     The env file that the bootstrap loaded.
#   --state-path   The directory with the mutex files. Default: ~/.macos-bootstrap.
#   --baseline     The directory where run.sh recorded what Homebrew had before the run (formulae.txt, casks.txt,
#                  taps.txt). Without it, everything Homebrew has counts as installed by the modules.

set -o pipefail

SCRIPT_PATH="$(
  cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1
  pwd -P
)"
REPO_PATH="$(cd "$SCRIPT_PATH/../.." && pwd -P)"

ENV_FILE=""
MUTEX_PATH="$HOME/.macos-bootstrap"
BASELINE_PATH=""
FAILURES=0
CHECKS=0

function parse_arguments() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --env-file) ENV_FILE="$2"; shift ;;
      --state-path) MUTEX_PATH="$2"; shift ;;
      --baseline) BASELINE_PATH="$2"; shift ;;
      *)
        echo >&2 "Unknown argument: $1"
        return 1
        ;;
    esac
    shift
  done
  if [ ! -f "$ENV_FILE" ]; then
    echo >&2 "Name the env file of the run with --env-file."
    return 1
  fi
}

# Runs a command and reports whether it passed. The command's output is shown only when it fails.
#
# Usage: check <description> <command> [arguments]
function check() {
  local -r description="$1"
  shift
  CHECKS=$((CHECKS + 1))
  local output
  if output=$("$@" 2>&1); then
    echo "  ok    $description"
  else
    echo "  FAIL  $description"
    if [ -n "$output" ]; then
      echo "$output" | sed 's/^/          /'
    fi
    FAILURES=$((FAILURES + 1))
  fi
}

function fail() {
  CHECKS=$((CHECKS + 1))
  FAILURES=$((FAILURES + 1))
  echo "  FAIL  $*"
}

# Assertions that the checks use.

function is_command() {
  command -v "$1"
}

function is_directory() {
  [ -d "$1" ] || { echo "$1 is not a directory"; return 1; }
}

function is_file() {
  [ -f "$1" ] || { echo "$1 is not a file"; return 1; }
}

function is_absent() {
  [ ! -e "$1" ] || { echo "$1 exists"; return 1; }
}

function is_app() {
  [ -d "/Applications/$1" ] || { echo "/Applications/$1 is missing"; return 1; }
}

# Usage: links_to <link> <target>
function links_to() {
  [ -L "$1" ] || { echo "$1 is not a symlink"; return 1; }
  [ "$(readlink "$1")" == "$2" ] || { echo "$1 links to $(readlink "$1"), not $2"; return 1; }
}

# Usage: output_matches <extended regular expression> <command> [arguments]
function output_matches() {
  local -r pattern="$1"
  shift
  local output
  output=$("$@" 2>&1) || { echo "$output"; return 1; }
  grep -Eq "$pattern" <<< "$output" || { echo "The output does not match /$pattern/:"; echo "$output"; return 1; }
}

# Usage: default_is <domain> <key> <value>
function default_is() {
  local value
  value=$(defaults read "$1" "$2" 2>&1) || { echo "$value"; return 1; }
  [ "$value" == "$3" ] || { echo "defaults read $1 $2 is '$value', not '$3'"; return 1; }
}

# Passes when the default is an empty array: `defaults read` prints "(" and ")" with nothing between them. A missing key
# fails, because the macos-dock-clear module writes the empty array and does not delete the key.
#
# Usage: default_is_empty_array <domain> <key>
function default_is_empty_array() {
  local value
  value=$(defaults read "$1" "$2" 2>&1) || { echo "$value"; return 1; }
  [ "$(tr -d '[:space:]' <<< "$value")" == "()" ] || { echo "defaults read $1 $2 is not an empty array:"; echo "$value"; return 1; }
}

function has_formula() {
  [ -n "$(brew list --formula --versions "${1##*/}")" ] || { echo "The formula $1 is not installed"; return 1; }
}

function has_cask() {
  [ -n "$(brew list --cask --versions "${1##*/}")" ] || { echo "The cask $1 is not installed"; return 1; }
}

# Prints "<kind> <name>" for every Homebrew package that a module installs through the helpers.
function module_packages() {
  local -r module_file="$REPO_PATH/modules/$1/install.sh"
  sed -nE \
    -e 's/^[[:space:]]*install_homebrew_package[[:space:]]+"([^"]+)".*/formula \1/p' \
    -e 's/^[[:space:]]*install_homebrew_cask[[:space:]]+"([^"]+)".*/cask \1/p' \
    -e 's/^[[:space:]]*install_homebrew_tap_package[[:space:]]+"([^"]+)"[[:space:]]+"([^"]+)"[[:space:]]+"([^"]+)".*/\1 \2\/\3/p' \
    "$module_file"
}

# The checks of each module. A module that runs must have one: verify_<module name with _ for ->.

function verify_homebrew() {
  check "brew is on the PATH" is_command brew
  check "brew --version runs" brew --version
}

function verify_shell_utils() {
  local command
  for command in bat gls dos2unix gsed ipcalc jq nc pwsh shellcheck sops watch yq; do
    check "$command is on the PATH" is_command "$command"
  done
}

function verify_bash() {
  check "Homebrew's bash is version 5 or later" output_matches 'version ([5-9]|[1-9][0-9])\.' "$(brew --prefix)/bin/bash" --version
}

function verify_zsh() {
  check "Oh My Zsh is installed" is_directory "$HOME/.oh-my-zsh"
  check ".zshrc links to the dotfiles" links_to "$HOME/.zshrc" "$DOTFILES_BASE_PATH/.zshrc"
  check "zsh loads .zshrc with Oh My Zsh" output_matches '^loaded 1$' \
    env TERM=xterm-256color zsh -i -c 'echo "loaded $MACOSBS_TEST_ZSHRC_LOADED"'
}

function verify_zsh_powerline() {
  check "powerlevel10k is installed" is_directory "$HOME/.oh-my-zsh/custom/themes/powerlevel10k"
  local font
  for font in "Regular" "Bold" "Italic" "Bold Italic"; do
    check "The font MesloLGS NF $font is installed" is_file "$HOME/Library/Fonts/MesloLGS NF $font.ttf"
  done
  check ".p10k.zsh links to the dotfiles" links_to "$HOME/.p10k.zsh" "$DOTFILES_BASE_PATH/.p10k.zsh"
}

function verify_zsh_auto_suggestions() {
  check "zsh-autosuggestions is installed" is_directory "$HOME/.oh-my-zsh/custom/plugins/zsh-autosuggestions"
}

function verify_gnupg() {
  check "gpg is on the PATH" is_command gpg
  local item
  for item in crls.d openpgp-revocs.d private-keys-v1.d trustdb.gpg; do
    check "$HOME/.gnupg/$item links to the dotfiles" links_to "$HOME/.gnupg/$item" "$DOTFILES_BASE_PATH/.gnupg/$item"
  done
  check "gpg reads the keyring" gpg --batch --list-keys
}

function verify_git_config() {
  check ".gitconfig links to the dotfiles" links_to "$HOME/.gitconfig" "$DOTFILES_BASE_PATH/.gitconfig"
  check "git reads user.name from the dotfiles" output_matches '^macOS Bootstrap Test$' git config --global user.name
}

function verify_pass() {
  check "pass is on the PATH" is_command pass
  check ".password-store links to the dotfiles" links_to "$HOME/.password-store" "$DOTFILES_BASE_PATH/.password-store"
}

function verify_ssh() {
  check ".ssh links to the dotfiles" links_to "$HOME/.ssh" "$DOTFILES_BASE_PATH/.ssh"
  check "$HOME/.ssh/config has mode 644" output_matches '^644$' stat -f '%Lp' "$HOME/.ssh/config"
  check "ssh reads the config from the dotfiles" output_matches "^addkeystoagent true" ssh -G example.invalid
}

function verify_pre_commit() {
  check "pre-commit is on the PATH" is_command pre-commit
  check "git's template directory is ~/.git-template" output_matches "^$HOME/.git-template$|^~/.git-template$" \
    git config --global init.templateDir
  check "The template has the pre-commit hook" is_file "$HOME/.git-template/hooks/pre-commit"
}

function verify_git_crypt() {
  check "git-crypt is on the PATH" is_command git-crypt
}

function verify_hunspell() {
  check "hunspell is on the PATH" is_command hunspell
  check "The en_US dictionary is installed" is_file "$HOME/Library/Spelling/en_US.dic"
  check "hunspell finds a misspelled word" output_matches '^helo$' sh -c 'echo "helo world" | hunspell -d en_US -l'
}

function verify_packer() {
  check "packer runs" packer version
}

function verify_k8s() {
  check "kubectl runs" kubectl version --client
  check "helm runs" helm version
}

function verify_python() {
  check "pyenv is on the PATH" is_command pyenv
  check "pipx is on the PATH" is_command pipx
  check "$HOME/.python-version names a Python version" output_matches '^3\.[0-9]+\.[0-9]+$' cat "$HOME/.python-version"
  check "pyenv's Python runs" sh -c 'cd "$HOME" && pyenv exec python --version'
}

function verify_nodejs() {
  check "NVM is installed" is_file "$HOME/.nvm/nvm.sh"
  check "NVM's default node runs" bash -c '. "$HOME/.nvm/nvm.sh" && nvm use default >/dev/null && node --version'
}

function verify_go() {
  check "go runs" go version
}

function verify_terraform() {
  local command
  for command in terragrunt tfenv tfsec tflint; do
    check "$command is on the PATH" is_command "$command"
  done
  check "terraform runs through tfenv" terraform version
}

function verify_aws_cli() {
  check "aws runs" /usr/local/bin/aws --version
}

function verify_az() {
  check "az runs" az version
}

function verify_gcloud() {
  check "gcloud runs" gcloud --version
}

function verify_gh() {
  check "gh runs" gh --version
}

function verify_mas() {
  check "mas runs" mas version
}

function verify_raycast() {
  check "Raycast is installed" is_app "Raycast.app"
}

function verify_1password() {
  check "1Password is installed" is_app "1Password.app"
  check "op runs" op --version
}

function verify_chrome() {
  check "Google Chrome is installed" is_app "Google Chrome.app"
}

function verify_bartender() {
  check "Bartender is installed" sh -c 'ls -d /Applications/Bartender*.app'
}

function verify_docker() {
  check "docker is on the PATH" is_command docker
  check "docker-compose runs" docker-compose version
  case "$MACOSBS__DOCKER_RUNTIME" in
    colima) check "colima runs" colima version ;;
    docker-desktop) check "Docker Desktop is installed" is_app "Docker.app" ;;
  esac
}

function verify_iterm() {
  check "iTerm2 is installed" is_app "iTerm.app"
  check "iTerm2 reads its preferences from the dotfiles" \
    default_is com.googlecode.iterm2 PrefsCustomFolder "$DOTFILES_BASE_PATH/Settings/iTerm2"
  check "iTerm2 loads its preferences from that folder" \
    default_is com.googlecode.iterm2 LoadPrefsFromCustomFolder "1"
}

function verify_keybase() {
  check "Keybase is installed" is_app "Keybase.app"
}

function verify_vscode() {
  check "Visual Studio Code is installed" is_app "Visual Studio Code.app"
}

function verify_postman() {
  check "Postman is installed" is_app "Postman.app"
}

function verify_displayplacer() {
  check "displayplacer is on the PATH" is_command displayplacer
}

function verify_macos_dock_clear() {
  check "The dock has no persistent apps" default_is_empty_array com.apple.dock persistent-apps
  check "The dock has no recent apps" default_is_empty_array com.apple.dock recent-apps
}

function verify_macos_dock_autohide() {
  check "The dock hides automatically" default_is com.apple.dock autohide 1
}

function verify_macos_disable_natural_scrolling() {
  check "Natural scrolling is off" default_is NSGlobalDomain com.apple.swipescrolldirection 0
}

function verify_macos_show_hidden_files() {
  check "Finder shows hidden files" default_is com.apple.finder AppleShowAllFiles 1
}

function verify_macos_remove_builtin_apps() {
  local app
  for app in GarageBand Keynote Numbers Pages iMovie; do
    check "$app is not installed" is_absent "/Applications/$app.app"
  done
}

# Prints the modules in the order bootstrap.sh runs them.
function bootstrap_modules() {
  sed -nE 's/^[[:space:]]*run_module "([^"]+)".*/\1/p' "$REPO_PATH/bootstrap.sh"
}

# Checks that each module ran or was opted out as the profile says, then runs the checks of each module that ran.
function verify_modules() {
  # bootstrap.sh decides from the same variables, so this asks it what it should have done.
  # shellcheck source=../../bootstrap.sh
  . "$REPO_PATH/bootstrap.sh"
  set +e

  local module expected recorded
  for module in $(bootstrap_modules); do
    expected="$(should_run_module "$module" 2>/dev/null < /dev/null)"
    recorded="$(cat "$MUTEX_PATH/.macosbs-mutex--$module" 2>/dev/null)"

    echo "Module $module (expected: $([ "$expected" == "true" ] && echo run || echo opted out))"
    if [ "$expected" == "true" ]; then
      if [ "$recorded" != "ran" ]; then
        fail "The module did not run (its mutex file says '${recorded:-nothing}')"
        continue
      fi
      RAN_MODULES+=("$module")

      local function_name
      function_name="verify_${module//-/_}"
      if declare -F "$function_name" >/dev/null; then
        "$function_name"
      else
        fail "verify.sh has no checks for this module; add $function_name"
      fi

      local kind name
      while read -r kind name; do
        case "$module:$name" in
          # The docker module installs only the runtime that the profile chooses; verify_docker checks it.
          docker:colima|docker:docker-desktop) continue ;;
        esac
        case "$kind" in
          formula) check "The formula $name is installed" has_formula "$name" ;;
          cask) check "The cask $name is installed" has_cask "$name" ;;
        esac
      done < <(module_packages "$module")
    elif [ "$recorded" != "opted-out" ]; then
      fail "The module was not opted out (its mutex file says '${recorded:-nothing}')"
    else
      echo "  ok    opted out"
    fi
  done
}

# Prints, one per line, the names of the formulae, casks, and taps that the run added, or that the modules install.
function installed_by_run() {
  {
    comm -13 <(sort "$BASELINE_PATH/formulae.txt") <(brew list --formula -1 | sort)
    comm -13 <(sort "$BASELINE_PATH/casks.txt") <(brew list --cask -1 | sort)
    comm -13 <(sort "$BASELINE_PATH/taps.txt") <(brew tap | sort)
    local module kind name
    for module in "${RAN_MODULES[@]}"; do
      while read -r kind name; do
        echo "$name"
        echo "${name##*/}"
        if [[ "$name" == */*/* ]]; then
          echo "${name%/*}"
        fi
      done < <(module_packages "$module")
    done
  } | sort -u
}

# Runs `brew doctor`. When Homebrew had no formulae before the run (a new Mac), every warning fails, except the one about
# macOS's own root certificates. Otherwise (a CI
# runner image comes with many packages), it fails on each warning that names a package that the run installed;
# warnings that name only packages of the environment are shown, but do not fail.
function verify_brew_doctor() {
  echo "brew doctor"
  if [ -z "$BASELINE_PATH" ]; then
    BASELINE_PATH="$(mktemp -d)"
    touch "$BASELINE_PATH/formulae.txt" "$BASELINE_PATH/casks.txt" "$BASELINE_PATH/taps.txt"
  fi

  local -r names_path="$(mktemp)"
  installed_by_run > "$names_path"

  local output
  # brew doctor exits with 1 when it has warnings. Homebrew colors its output in CI even without a terminal, so the
  # color codes are removed.
  output="$(HOMEBREW_NO_COLOR=1 brew doctor 2>&1 | sed $'s/\x1b\\[[0-9;]*m//g')" || true
  # In GitHub Actions, Homebrew prints each warning as a workflow command on one line ("::warning::<text>"), with its
  # line breaks encoded as %0A.
  output="$(sed 's/^::warning::/Warning: /' <<< "$output")"
  output="${output//%0A/$'\n'}"
  output="${output//%25/%}"
  if [ -z "$output" ] || grep -q "Your system is ready to brew" <<< "$output"; then
    check "brew doctor has no warnings" true
    return
  fi

  # Split the output into warnings: each starts with "Warning:".
  local warning="" line
  local -a warnings=()
  while IFS= read -r line; do
    if [[ "$line" == Warning:* ]]; then
      if [ -n "$warning" ]; then
        warnings+=("$warning")
      fi
      warning="$line"
    elif [ -n "$warning" ]; then
      warning="$warning"$'\n'"$line"
    fi
  done <<< "$output"
  if [ -n "$warning" ]; then
    warnings+=("$warning")
  fi
  if [ "${#warnings[@]}" -eq 0 ]; then
    fail "brew doctor printed output that has no warnings in it:"
    echo "$output" | sed 's/^/          /'
    return
  fi

  local name named
  local baseline_has_packages="true"
  if [ ! -s "$BASELINE_PATH/formulae.txt" ]; then
    baseline_has_packages="false"
  fi
  for warning in "${warnings[@]}"; do
    # macOS's own certificate bundle (/etc/ssl/cert.pem) has roots that Homebrew warns about on a new macOS release. No
    # module changes that file, so this one warning is only noted.
    if [[ "$warning" == "Warning: Root certificates in /etc/ssl/cert.pem"* ]]; then
      echo "  note  brew doctor warns about macOS's own root certificates, which no module changes:"
      echo "$warning" | sed 's/^/          /'
      continue
    fi
    if [ "$baseline_has_packages" == "false" ]; then
      fail "brew doctor has a warning on a Mac that had no Homebrew packages before the run:"
      echo "$warning" | sed 's/^/          /'
      continue
    fi
    named=""
    while IFS= read -r name; do
      [ -n "$name" ] || continue
      # A whole word or a path segment: "tfsec", "hashicorp/tap", ".../Cellar/python@3.14/..."
      if grep -Eq "(^|[^A-Za-z0-9@._+-])$(echo "$name" | sed 's/[.+@]/\\&/g')([^A-Za-z0-9@._+-]|$)" <<< "$warning"; then
        named="$named $name"
      fi
    done < "$names_path"

    if [ -n "$named" ]; then
      fail "brew doctor warns about what the modules installed:$named"
      echo "$warning" | sed 's/^/          /'
    else
      echo "  note  brew doctor warns about the environment, not about what the modules installed:"
      echo "$warning" | sed 's/^/          /'
    fi
  done
  rm -f "$names_path"
}

function main() {
  parse_arguments "$@" || return 1

  set -a
  # shellcheck disable=SC1090
  . "$ENV_FILE"
  set +a
  export DOTFILES_BASE_PATH="$MACOSBS__DOTFILES_BASE_PATH"

  local brew_path
  for brew_path in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [ -x "$brew_path" ]; then
      eval "$("$brew_path" shellenv)"
      break
    fi
  done

  RAN_MODULES=()
  verify_modules
  if hash brew 2>/dev/null; then
    verify_brew_doctor
  else
    fail "brew is not installed, so brew doctor cannot run"
  fi

  echo ""
  echo "$CHECKS checks, $FAILURES failed."
  [ "$FAILURES" -eq 0 ]
}

# Run only when this file is executed, not when a test sources it.
if [ "${BASH_SOURCE[0]}" == "$0" ]; then
  main "$@"
fi
