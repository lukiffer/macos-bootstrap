#!/usr/bin/env bash

function describe_actions() {
  echo "   📦  Install NVM from source"
  echo "   📦  Install latest stable runtime"
  echo "   🛠  Set latest stable as the default runtime"
}

function install() {
  echo "Finding latest installer version..."
  # The latest release page redirects to the tag of the release. This avoids the GitHub API, which limits requests
  # without a token.
  local -r latest_url=$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/nvm-sh/nvm/releases/latest)
  local -r version="${latest_url##*/}"
  if [ -z "$version" ] || [ "$version" == "latest" ]; then
    echo >&2 "Could not find the latest NVM release (got $latest_url)."
    return 1
  fi

  echo "Installing NVM $version..."
  curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/$version/install.sh" | bash

  echo "Loading NVM..."
  export NVM_DIR="$HOME/.nvm"
  # nvm.sh does not work with errexit, so it runs without it, and the result of each command is checked instead.
  set +e
  # shellcheck disable=SC1091
  \. "$NVM_DIR/nvm.sh" || { echo >&2 "Could not load NVM."; return 1; }

  echo "Installing latest stable runtime..."
  nvm install stable || { echo >&2 "Could not install the latest stable runtime."; return 1; }

  echo "Setting default NodeJS runtime..."
  nvm "alias" default stable || { echo >&2 "Could not set the default runtime."; return 1; }
  set -e
}
