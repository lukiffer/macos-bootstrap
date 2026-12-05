#!/usr/bin/env bash

function describe_actions() {
  echo "   📦  Install the latest terragrunt package from Homebrew"
  echo "   📦  Install the latest tfenv package from Homebrew"
  echo "   📦  Install the latest tfsec package from Homebrew"
  echo "   📦  Install the latest tflint cask from the terraform-linters/tap Homebrew tap"
  echo "   🔐  Trust only the cask terraform-linters/tap/tflint (Homebrew ignores untrusted taps)"
  echo "   📦  Install the latest Terraform version via tfenv"
  echo "   🛠  Configure tfenv to use the latest version by default"
}

function install() {
  install_homebrew_package "terragrunt"

  install_homebrew_package "tfenv"
  install_homebrew_package "tfsec"
  install_homebrew_tap_package "cask" "terraform-linters/tap" "tflint"

  tfenv install latest
  tfenv use latest
}
