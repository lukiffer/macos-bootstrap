#!/usr/bin/env bash

function describe_actions() {
  echo "   📦  Install iTerm2"
  echo "   🛠  Configure syncing of iTerm configuration"
}

function install() {
  local -r iterm_path="/Applications/iTerm.app"
  if [ -d "$iterm_path" ]; then
    echo "iTerm2 is already installed at $iterm_path"
  else
    echo "Installing iTerm2..."
    install_homebrew_cask "iterm2"
    echo "iTerm2 installed."

    local -r preferences_path="$DOTFILES_BASE_PATH/Settings/iTerm2"
    if [ -f "$preferences_path/com.googlecode.iterm2.plist" ]; then
      echo "Configuring iTerm preferences syncing..."
      defaults write com.googlecode.iterm2 PrefsCustomFolder "$preferences_path"
      # Without this flag, iTerm2 stores the folder but keeps loading its default preferences.
      defaults write com.googlecode.iterm2 LoadPrefsFromCustomFolder -bool true
      echo "Syncing of iTerm preferences enabled."
    else
      echo "Note: $preferences_path/com.googlecode.iterm2.plist does not exist, so iTerm2 keeps its local preferences."
    fi
  fi
}
