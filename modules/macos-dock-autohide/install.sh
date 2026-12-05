#!/usr/bin/env bash

function describe_actions() {
  echo "   🛠  Configure the macOS dock to auto-hide"
}

function install() {
  # This writes the preference directly. Setting it through System Events needs an automation permission, which
  # macOS asks the user for in a dialog.
  defaults write com.apple.dock autohide -bool true

  # Restart the dock process. It is not running when no user is logged in to the desktop, which is not an error.
  killall Dock || true
}
