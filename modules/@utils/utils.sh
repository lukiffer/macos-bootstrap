#!/usr/bin/env bash

function confirm() {
  local -r environment_override="MACOSBS__$1"
  local -r prompt="$2"
  local result="false"

  if [ -z "${!environment_override}" ]; then
    # No preference was specified in the environment
    echo >&2 "$prompt (y/N)"
    read -r confirm
    if [ "$confirm" == "y" ]; then
      result="true"
    else
      result="false"
    fi
  else
    case "${!environment_override}" in
      true|false)
        result="${!environment_override}"
        ;;
      *)
        echo >&2 "$environment_override must be true or false."
        return 1
        ;;
    esac
  fi

  echo "$result"
}

# Asks the user to pick one of several options and prints the chosen value.
#
# Usage: choose <NAME> <prompt> <default> <value>:<label> [<value>:<label> ...]
#
# The environment variable MACOSBS__<NAME> answers the question without a prompt. Its value must be one of the option
# values. An empty answer, or one that is not an option number, selects the default.
function choose() {
  local -r environment_override="MACOSBS__$1"
  local -r prompt="$2"
  local -r default="$3"
  shift 3

  local -a values=()
  local -a labels=()
  local option
  for option in "$@"; do
    values+=("${option%%:*}")
    labels+=("${option#*:}")
  done

  local value
  if [ -n "${!environment_override}" ]; then
    for value in "${values[@]}"; do
      if [ "$value" == "${!environment_override}" ]; then
        echo "$value"
        return 0
      fi
    done
    echo >&2 "$environment_override must be one of: ${values[*]}"
    return 1
  fi

  echo >&2 "$prompt"
  local index
  for index in "${!values[@]}"; do
    if [ "${values[$index]}" == "$default" ]; then
      echo >&2 "  $((index + 1))) ${labels[$index]} (default)"
    else
      echo >&2 "  $((index + 1))) ${labels[$index]}"
    fi
  done

  local answer
  read -r answer
  if [[ "$answer" =~ ^[0-9]+$ ]] && [ "$answer" -ge 1 ] && [ "$answer" -le "${#values[@]}" ]; then
    echo "${values[$((answer - 1))]}"
  else
    echo "$default"
  fi
}

function install_homebrew_package() {
  local -r package_name="$1"
  echo "Installing homebrew package $package_name..."
  brew install "$package_name"
}

function install_homebrew_cask() {
  local -r cask_name="$1"
  echo "Installing homebrew cask $cask_name..."
  brew install --cask "$cask_name"
}

# Installs a formula or cask from a third-party tap. Homebrew ignores taps that the user has not trusted, so this
# trusts only the one formula or cask that it installs, not the whole tap.
#
# Usage: install_homebrew_tap_package <formula|cask> <tap> <name>
function install_homebrew_tap_package() {
  local -r kind="$1"
  local -r tap="$2"
  local -r name="$3"

  echo "Installing homebrew $kind $tap/$name..."
  brew tap "$tap"
  brew trust "--$kind" "$tap/$name"
  brew install "--$kind" "$tap/$name"
}

function install_app_from_dmg() {
  local -r dmg_url="$1"
  local -r app_name="$2"
  local -r mount="$HOME/.install"

  echo "Downloading DMG from $dmg_url..."
  curl -fsSL "$dmg_url" > install.dmg

  echo "Mounting DMG..."
  hdiutil attach install.dmg -mountpoint "$mount"

  echo "Copying application to /Applications..."
  cp -R "$mount/$app_name" /Applications/

  echo "Unmounting DMG..."
  hdiutil detach "$mount"

  echo "Removing DMG..."
  rm -rf install.dmg
}
