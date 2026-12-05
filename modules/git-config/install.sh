#!/usr/bin/env bash

function describe_actions() {
  echo "   🛠  Configure syncing of .gitconfig (an existing .gitconfig is moved aside)"
}

function install() {
  echo "Symlinking .gitconfig from $DOTFILES_BASE_PATH..."
  link_dotfile ".gitconfig"
}
