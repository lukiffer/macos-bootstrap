#!/usr/bin/env bash

set -e

SCRIPT_PATH="$(
  cd "$(dirname "${BASH_SOURCE[0]}")"
  pwd -P
)"

# The directory that holds the mutex files of the modules that have run. bootstrap sets it again after it loads the env
# file, which can set MACOSBS__STATE_PATH.
STATE_PATH="${MACOSBS__STATE_PATH:-$HOME/.macos-bootstrap}"

# Prints the name of the environment variable that answers the run prompt of a module, e.g. MACOSBS__RUN_AWS_CLI for
# the module aws-cli.
function module_override_name() {
  local -r module_name="$1"
  echo "MACOSBS__RUN_$(echo "$module_name" | tr '[:lower:]-' '[:upper:]_')"
}

# Prints true when the module should run and false when it should not. MACOSBS__RUN_<MODULE> answers the prompt for one
# module, and MACOSBS__RUN_ALL for every module that has no answer of its own. Without either, it asks the user.
function should_run_module() {
  local -r module_name="$1"
  local -r override_name="$(module_override_name "$module_name")"
  local answer="${!override_name}"
  local answer_source="$override_name"

  if [ -z "$answer" ]; then
    answer="$MACOSBS__RUN_ALL"
    answer_source="MACOSBS__RUN_ALL"
  fi

  case "$answer" in
    true|false)
      echo >&2 "Using $answer_source=$answer for module $module_name."
      echo "$answer"
      ;;
    "")
      echo >&2 "Do you want to run this module? (y/N)"
      local install
      # An empty or closed input counts as no.
      read -r install || true
      if [ "$install" == "y" ]; then
        echo "true"
      else
        echo "false"
      fi
      ;;
    *)
      echo >&2 "$answer_source must be true or false, not '$answer'."
      return 1
      ;;
  esac
}

# Puts Homebrew on the PATH once it is installed, so that every module after the homebrew module can use it. A new
# login shell would do this through .zprofile, but this script and the modules run in the shell that started it.
function load_homebrew_environment() {
  if hash brew 2>/dev/null; then
    return 0
  fi

  local brew_path
  for brew_path in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [ -x "$brew_path" ]; then
      eval "$("$brew_path" shellenv)"
      return 0
    fi
  done
}

function run_module() {
  local -r module_name="$1"
  local -r module_path="$SCRIPT_PATH/modules/$module_name/install.sh"
  local -r mutex_path="$STATE_PATH/.macosbs-mutex--$module_name"

  # Check if a mutex for a module exists; don't run the same module again
  if [ -f "$mutex_path" ]; then
    echo "The module $module_name has already been run and won't be run again."
    return
  fi

  # Print the module banner
  echo "--------------------------------------------------------------------------------"
  echo " Module: $module_name"
  echo ""
  echo " This module will:"
  bash -c '. "$1" && describe_actions' bash "$module_path"
  echo ""
  echo "--------------------------------------------------------------------------------"

  local run
  run="$(should_run_module "$module_name")"

  local result
  if [ "$run" == "true" ]; then
    load_homebrew_environment

    # Run the module with the utilities sourced. A command that fails stops the module (errexit), and a failed module
    # stops the bootstrap sequence without writing its mutex, so the next run tries it again.
    if ! bash -c 'set -eo pipefail; . "$1"; . "$2"; install' bash "$SCRIPT_PATH/modules/@utils/utils.sh" "$module_path"
    then
      echo >&2 ""
      echo >&2 "The module $module_name failed. Fix the problem and run the bootstrap again to continue from this module."
      exit 1
    fi
    result="ran"
  else
    echo "Opted out of module $module_name"
    result="opted-out"
  fi

  # Write a mutex file to prevent duplicate runs of the same module. It records whether the module ran.
  echo "$result" > "$mutex_path"

  echo "Finished module $module_name."
  echo ""
}

# Loads the environment file, which can answer every prompt (see the README). MACOSBS__ENV_FILE names the file; it
# defaults to .macos-bootstrap.env in the repository. A MACOSBS__ variable that is already set in the environment keeps
# its value; the file's value for it is ignored.
function load_environment() {
  local env_path="$SCRIPT_PATH/.macos-bootstrap.env"

  if [ -n "$MACOSBS__ENV_FILE" ]; then
    env_path="$MACOSBS__ENV_FILE"
    if [ ! -f "$env_path" ]; then
      echo >&2 "MACOSBS__ENV_FILE is $env_path, but that file does not exist."
      return 1
    fi
  fi

  if [ -f "$env_path" ]; then
    echo "Loading the environment file $env_path..."
    # Remember the MACOSBS__ variables that are set now, to put their values back after the file has set them.
    local name
    local -a kept_names=() kept_values=()
    for name in $(compgen -v | grep '^MACOSBS__' || true); do
      kept_names+=("$name")
      kept_values+=("${!name}")
    done

    set -a
    # shellcheck disable=SC1090
    . "$env_path"
    set +a

    local index
    for index in "${!kept_names[@]}"; do
      export "${kept_names[$index]}=${kept_values[$index]}"
    done
    echo "Environment file loaded."
  fi
}

function init_dotfiles() {
  if [ -n "$MACOSBS__DOTFILES_BASE_PATH" ]; then
    echo "Using MACOSBS__DOTFILES_BASE_PATH for dotfiles: $MACOSBS__DOTFILES_BASE_PATH"
    export DOTFILES_BASE_PATH="$MACOSBS__DOTFILES_BASE_PATH"
    return
  fi

  local dotfile_sync
  case "$MACOSBS__USE_ICLOUD_DOTFILES" in
    true)
      dotfile_sync="y"
      ;;
    false)
      dotfile_sync="n"
      ;;
    "")
      echo "Do you want to use iCloud Drive to sync your dotfiles? (y/N)"
      echo ""
      read -r dotfile_sync || true
      ;;
    *)
      echo >&2 "MACOSBS__USE_ICLOUD_DOTFILES must be true or false, not '$MACOSBS__USE_ICLOUD_DOTFILES'."
      return 1
      ;;
  esac

  if [ "$dotfile_sync" == "y" ]; then
    echo "Using iCloud Drive for dotfile synchronization."
    export DOTFILES_BASE_PATH="$HOME/Library/Mobile Documents/com~apple~CloudDocs"
  else
    echo "Dotfile synchronization disabled (using local default paths)."
    export DOTFILES_BASE_PATH="$HOME"
  fi
}

# Homebrew 7 asks for confirmation before `brew install` and `brew upgrade` when they would install more than the
# named packages. The user has already chosen to run the module, so the bootstrap turns that question off, unless
# MACOSBS__HOMEBREW_ASK is true.
function configure_homebrew() {
  if [ "$MACOSBS__HOMEBREW_ASK" != "true" ]; then
    export HOMEBREW_NO_ASK=1
  fi
}

function bootstrap() {
  echo "Running bootstrap sequence..."
  # Load environment file if it exists
  load_environment

  STATE_PATH="${MACOSBS__STATE_PATH:-$HOME/.macos-bootstrap}"
  mkdir -p "$STATE_PATH"
  configure_homebrew

  # Initialize dotfiles from sync source
  init_dotfiles

  # Run installer modules in pre-defined order
  # We're installing homebrew first because we'll use it to install GNU versions of commands that we'll use in other modules.
  run_module "homebrew"
  run_module "shell-utils"

  # We're installing bash to allow subsequent modules to use bash 4/5 features.
  run_module "bash"

  # Install Oh My Zsh and related shell plugins
  run_module "zsh"
  run_module "zsh-powerline"
  run_module "zsh-auto-suggestions"

  # Install and configure gnupg
  run_module "gnupg"

  # Configure syncing of .gitconfig
  run_module "git-config"

  # Install and configure passwordstore
  run_module "pass"

  # Configure SSH key and config synchronization
  run_module "ssh"

  # Install and configure CLI developer tools
  run_module "pre-commit"
  run_module "git-crypt"
  run_module "hunspell"
  run_module "packer"
  run_module "k8s"

  # Install frameworks and runtimes
  run_module "python"
  run_module "nodejs"
  run_module "go"
  run_module "terraform"

  # Install cloud service provider SDKs and CLI tools
  run_module "aws-cli"
  run_module "az"
  run_module "gcloud"
  run_module "gh"

  # Install applications
  run_module "mas"
  run_module "raycast"
  run_module "1password"
  run_module "chrome"
  run_module "bartender"
  run_module "magnet"
  run_module "docker"
  run_module "iterm"
  run_module "synalyze-it-pro"
  run_module "kaleidoscope"
  run_module "keybase"
  run_module "vscode"
  run_module "xcode"
  run_module "menubar-clock"
  run_module "integrity-pro"
  run_module "postman"
  run_module "slack"
  run_module "microsoft-remote-desktop"

  # Install other utilities
  run_module "displayplacer"

  # Configure the macOS settings
  run_module "macos-dock-clear"
  run_module "macos-dock-autohide"
  run_module "macos-disable-natural-scrolling"
  run_module "macos-show-hidden-files"

  # Remove bloatware
  run_module "macos-remove-builtin-apps"

  echo "Completed bootstrap sequence."
}

# Run the bootstrap only when this file is executed, not when a test sources it.
if [ "${BASH_SOURCE[0]}" == "$0" ]; then
  bootstrap "$@"
fi
