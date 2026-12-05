#!/usr/bin/env bash

function describe_actions() {
  echo "   🛠  Disable natural scrolling"
}

function install() {
  # Natural scrolling is on when this is true.
  defaults write NSGlobalDomain com.apple.swipescrolldirection -bool false
}
