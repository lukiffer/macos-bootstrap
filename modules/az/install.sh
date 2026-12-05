#!/usr/bin/env bash

function describe_actions() {
  echo "   📦  Install the latest azure-cli cask from Homebrew"
}

function install() {
  install_homebrew_cask "azure-cli"
}
