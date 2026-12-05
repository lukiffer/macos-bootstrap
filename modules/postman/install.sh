#!/usr/bin/env bash

function describe_actions() {
  echo "   📦  Installs the latest version of the Postman application"
}

function install() {
  install_app_from_zip "https://dl.pstmn.io/download/latest/osx" "Postman.app"
}
