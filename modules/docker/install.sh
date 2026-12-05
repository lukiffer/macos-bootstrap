#!/usr/bin/env bash

function describe_actions() {
  echo "   📦  Install the latest docker package from Homebrew"
  echo "   📦  Install the latest docker-compose package from Homebrew"
  echo "   📦  Install a container runtime of your choice: Colima, Docker Desktop, or none"
}

function install() {
  # Ask first, so that an invalid MACOSBS__DOCKER_RUNTIME fails before anything is installed.
  local runtime
  runtime=$(choose \
    "DOCKER_RUNTIME" \
    "Which container runtime do you want to install?" \
    "none" \
    "colima:Colima (command-line VM from Homebrew)" \
    "docker-desktop:Docker Desktop (GUI app; larger companies need a paid license)" \
    "none:None (install only the docker client)") || return 1

  install_homebrew_package "docker"
  install_homebrew_package "docker-compose"

  case "$runtime" in
    colima)
      install_homebrew_package "colima"
      ;;
    docker-desktop)
      install_homebrew_cask "docker-desktop"
      ;;
    *)
      echo "No container runtime will be installed."
      ;;
  esac
}
