#!/usr/bin/env bash

function describe_actions() {
  echo "   📦  Install Visual Studio Code"
}

function install() {
  install_app_from_zip "https://go.microsoft.com/fwlink/?LinkID=620882" "Visual Studio Code.app"
}
