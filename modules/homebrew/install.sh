#!/usr/bin/env bash

function describe_actions() {
  echo "   📦  Install homebrew"
  echo "   📦  Upgrade homebrew packages (optional, recommended)"
  echo "   🧹  Remove unused dependencies and old versions after the upgrade"
}

function install() {
  if hash brew 2>/dev/null; then
    echo "Homebrew is already installed."
  else
    # MACOSBS__HOMEBREW_NONINTERACTIVE=true answers the installer's "Press RETURN to continue" prompt.
    if [ "$MACOSBS__HOMEBREW_NONINTERACTIVE" == "true" ]; then
      export NONINTERACTIVE=1
    fi
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

    local brew_path="/opt/homebrew/bin/brew"
    if [ ! -x "$brew_path" ]; then
      brew_path="/usr/local/bin/brew"
    fi

    # We'll use the default `.zprofile` to make sure we can use homebrew from a vanilla base install.
    # The assumption is that the preferred config will be symlinked in a later step.
    if ! grep -qs "$brew_path shellenv" "$HOME/.zprofile"; then
      echo "eval \"\$($brew_path shellenv)\"" >> "$HOME/.zprofile"
    fi

    eval "$("$brew_path" shellenv)"
  fi

  echo "Updating Homebrew..."
  brew update

  local upgrade_homebrew_packages
  upgrade_homebrew_packages=$(confirm \
    "UPGRADE_HOMEBREW_PACKAGES" \
    "Do you want to upgrade all installed homebrew packages (recommended)?") || return 1


  if [ "$upgrade_homebrew_packages" == "true" ]; then
    # Upgrade packages to the most current version in case they already exist.
    # We're doing this because Homebrew has a non-zero exit code if a package is already installed but isn't the latest.
    brew upgrade

    # Remove dependencies that no installed package needs any more, and old versions of upgraded packages.
    brew autoremove
    brew cleanup
  fi
}
