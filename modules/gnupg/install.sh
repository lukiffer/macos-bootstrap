#!/usr/bin/env bash

function describe_actions() {
  echo "   📦  Install the latest gnupg package from Homebrew"
  echo "   🛠  Configure syncing of the GPG keychain"
}

function install() {
  install_homebrew_package "gnupg"

  local -r gpg_config_path="$HOME/.gnupg"

  if [ -d "$gpg_config_path" ]; then
    echo "GPG configuration already exists at $gpg_config_path"
  else
    echo "Symlinking GPG configuration to $DOTFILES_BASE_PATH..."
    mkdir -p "$gpg_config_path"
    chmod 700 "$gpg_config_path"
    if [ -d "$DOTFILES_BASE_PATH/.gnupg" ]; then
      chmod 700 "$DOTFILES_BASE_PATH/.gnupg"
    fi

    link_dotfile ".gnupg/crls.d"
    link_dotfile ".gnupg/openpgp-revocs.d"
    link_dotfile ".gnupg/private-keys-v1.d"
    link_dotfile ".gnupg/trustdb.gpg"
  fi
}
