#!/usr/bin/env bash

function describe_actions() {
  echo "   📦  Install the latest packer package from the hashicorp/tap Homebrew tap"
}

function install() {
  install_homebrew_tap_package "formula" "hashicorp/tap" "packer"
}
