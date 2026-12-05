#!/usr/bin/env bash

function describe_actions() {
  echo "   ❌  Remove all persistent applications from the macOS dock"
  echo "   ❌  Remove all recent applications from the macOS dock"
}

function install() {
  # Remove all persistent apps from the dock
  defaults write com.apple.dock persistent-apps -array

  # Remove all recent apps from the dock
  defaults write com.apple.dock recent-apps -array

  # Restart the dock process. It is not running when no user is logged in to the desktop, which is not an error.
  killall Dock || true
}
