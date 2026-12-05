#!/usr/bin/env bash

function describe_actions() {
  echo "   📦  Install the latest bartender cask from Homebrew"
}

function install() {
  install_homebrew_cask "bartender"
}
