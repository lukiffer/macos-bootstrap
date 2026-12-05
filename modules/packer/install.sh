#!/usr/bin/env bash

function describe_actions() {
  echo "   📦  Install the latest packer package from the hashicorp/tap Homebrew tap"
  echo "   🔐  Trust only the formula hashicorp/tap/packer (Homebrew ignores untrusted taps)"
}

function install() {
  install_homebrew_tap_package "formula" "hashicorp/tap" "packer"
}
