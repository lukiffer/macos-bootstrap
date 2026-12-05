#!/usr/bin/env bash

set -e

# Each of these can be set in the environment, e.g. to bootstrap from a fork, a branch, or a local copy (a path or a
# file:// URL).
REPOSITORY_URL="${MACOSBS__REPOSITORY_URL:-https://github.com/lukiffer/macos-bootstrap.git}"
REPOSITORY_REF="${MACOSBS__REPOSITORY_REF:-main}"
REPOSITORY_PATH="${MACOSBS__REPOSITORY_PATH:-$HOME/.macos-bootstrap}"

function install_updates() {
  if [ "$MACOSBS__SKIP_UPDATES" == "true" ]; then
    echo "Skipping macOS updates (MACOSBS__SKIP_UPDATES is true)."
    return
  fi

  echo "Installing macOS updates..."
  sudo softwareupdate --install --all
  echo "Finished installing macOS updates."
}

function install_command_line_tools() {
  echo "Checking whether macOS command line tools are installed..."

  if xcode-select --print-path &> /dev/null; then
    echo "Command Line Tools are already installed."
  else
    echo "Command Line Tools are not yet installed. Installing..."
    # Source: https://apple.stackexchange.com/a/195963/35661
    touch /tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress
    local -r product=$(softwareupdate --list | grep "\*.*Command Line" | head -n 1 | awk -F": " '{print $2}' | xargs)
    if [ -z "$product" ]; then
      echo >&2 "Software Update does not list the Command Line Tools. Install them with 'xcode-select --install'."
      return 1
    fi
    sudo softwareupdate --install "$product" --verbose
    rm -f /tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress
    echo "Finished installing macOS Command Line Tools."
  fi
}

function install_rosetta() {
  processor=$(/usr/sbin/sysctl -n machdep.cpu.brand_string | grep -o "Intel" || true)
  if [[ -n "$processor" ]]; then
    echo "$processor processor installed. Skipping Rosetta installation."
  else
    if /usr/bin/pgrep oahd >/dev/null 2>&1; then
      echo "Rosetta is already installed and running."
    else
      sudo /usr/sbin/softwareupdate --install-rosetta --agree-to-license
      echo "Rosetta has been successfully installed."
    fi
  fi
}

function clone_repository() {
  if [ -d "$REPOSITORY_PATH/.git" ]; then
    echo "The bootstrap repository already exists at $REPOSITORY_PATH; using it as it is."
    echo "To update it, run: git -C \"$REPOSITORY_PATH\" pull"
    return
  fi

  echo "Cloning bootstrap repository $REPOSITORY_URL ($REPOSITORY_REF) to $REPOSITORY_PATH..."
  git clone "$REPOSITORY_URL" "$REPOSITORY_PATH"
  git -C "$REPOSITORY_PATH" checkout "$REPOSITORY_REF"
  echo "Finished cloning the repository."
}

function run_bootstrap() {
  echo "Running the bootstrap script..."
  pushd "$REPOSITORY_PATH"
    ./bootstrap.sh
  popd
}

function init() {
  install_updates
  install_command_line_tools
  install_rosetta
  clone_repository
  run_bootstrap
}

# Run only when this file is executed (including `bash -c "$(curl …)"`), not when a test sources it.
if [ -z "${BASH_SOURCE[0]}" ] || [ "${BASH_SOURCE[0]}" == "$0" ]; then
  init "$@"
fi
