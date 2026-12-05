#!/usr/bin/env bash

function describe_actions() {
  echo "   🛠  Configure syncing of SSH keys and config (an existing .ssh is moved aside)"
  echo "   🛠  Configure ssh-agent to use the macOS keychain to store SSH key passphrases"
}

function install() {
  echo "Symlinking .ssh folder to $DOTFILES_BASE_PATH..."
  link_dotfile ".ssh"

  local -r ssh_path="$HOME/.ssh"
  if [ -d "$ssh_path" ]; then
    echo "Setting permissions on the files in $ssh_path..."
    chmod 700 "$ssh_path/"
    local file
    for file in "$ssh_path"/*; do
      if [ -f "$file" ]; then
        chmod 600 "$file"
      fi
    done
    for file in "$ssh_path"/*.pub "$ssh_path/config" "$ssh_path/known_hosts"; do
      if [ -f "$file" ]; then
        chmod 644 "$file"
      fi
    done
  fi

  echo "Configuring ssh-agent to use macOS keychain..."
  if [ -z "$SSH_AUTH_SOCK" ] || [ ! -t 0 ]; then
    # ssh-add asks for key passphrases, which needs a terminal and a running agent.
    echo "No terminal or ssh-agent in this session. To add your keys later, run: ssh-add --apple-use-keychain"
  else
    # ssh-add fails when there is no default key to add, which is not an error for the bootstrap.
    ssh-add --apple-use-keychain || echo "ssh-add did not add any keys."
  fi
}
