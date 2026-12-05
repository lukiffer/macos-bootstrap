#!/usr/bin/env bash

function describe_actions() {
  echo "   📦  Install the latest raycast cask from Homebrew"
}

function install() {
  install_homebrew_cask "raycast"
}
