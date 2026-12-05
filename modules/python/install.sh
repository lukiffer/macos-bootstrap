#!/usr/bin/env bash

function describe_actions() {
  echo "   📦  Install the latest pyenv package from Homebrew"
  echo "   📦  Install the latest pipx package from Homebrew"
  echo "   📦  Install latest Python 3 version"
  echo "   🛠  Set the default runtime for the home directory"
}

function install() {
  # Homebrew's python stays linked: other formulae depend on it, and `brew doctor` warns about unlinked kegs. pyenv's
  # shims come first on the PATH once `pyenv init` runs in the shell profile.

  # Install pyenv
  install_homebrew_package "pyenv"

  # Install pipx
  install_homebrew_package "pipx"

  # We're using pyenv to list available versions instead of python.org because pyenv isn't always current.
  local -r version=$(pyenv install --list | grep '^[ ]*[0-9]\+\.[0-9]\+\.[0-9]\+$' | sort -rV | head -n 1 | xargs)

  # Install latest available python version
  pyenv install --skip-existing "$version"

  (cd "$HOME" && pyenv "local" "$version")
}
