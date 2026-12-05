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
  brew install --formula "$package_name"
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

# Copies an application from a disk image to /Applications. An application that is already there stays as it is.
#
# Usage: install_app_from_dmg <URL> <application name, e.g. "Google Chrome.app">
function install_app_from_dmg() {
  local -r dmg_url="$1"
  local -r app_name="$2"

  if [ -d "/Applications/$app_name" ]; then
    echo "$app_name is already installed in /Applications."
    return 0
  fi

  local -r download_path="$(mktemp -d)"
  local -r mount="$download_path/mount"

  echo "Downloading DMG from $dmg_url..."
  curl -fsSL "$dmg_url" > "$download_path/install.dmg"

  echo "Mounting DMG..."
  hdiutil attach "$download_path/install.dmg" -mountpoint "$mount" -nobrowse -noautoopen

  echo "Copying application to /Applications..."
  cp -R "$mount/$app_name" /Applications/

  echo "Unmounting DMG..."
  # macOS scans the copied application, which can keep the disk image busy for a few seconds.
  local attempt
  for attempt in 1 2 3 4 5; do
    if hdiutil detach "$mount" -quiet; then
      break
    elif [ "$attempt" -eq 5 ]; then
      hdiutil detach "$mount" -force
    else
      sleep 5
    fi
  done

  echo "Removing DMG..."
  rm -rf "$download_path"
}

# Copies an application from a zip archive to /Applications. An application that is already there stays as it is.
#
# Usage: install_app_from_zip <URL> <application name, e.g. "Postman.app">
function install_app_from_zip() {
  local -r zip_url="$1"
  local -r app_name="$2"

  if [ -d "/Applications/$app_name" ]; then
    echo "$app_name is already installed in /Applications."
    return 0
  fi

  local -r download_path="$(mktemp -d)"

  echo "Downloading $zip_url..."
  curl -fsSL "$zip_url" > "$download_path/install.zip"

  echo "Unzipping $app_name..."
  unzip -q "$download_path/install.zip" -d "$download_path"

  echo "Moving $app_name to /Applications..."
  mv "$download_path/$app_name" /Applications/

  echo "Removing the archive..."
  rm -rf "$download_path"
}

# Symlinks a file or directory in the home directory to the same path in the dotfiles directory ($DOTFILES_BASE_PATH),
# e.g. `link_dotfile .zshrc`. A file that is already at the target is moved aside to <target>.macosbs-backup-<time>.
# When the dotfiles directory is the home directory (dotfile synchronization is off), the file is already in place and
# nothing changes. When the dotfiles directory has no such file, it prints a warning and links nothing.
#
# Usage: link_dotfile <path relative to the home directory>
function link_dotfile() {
  local -r relative_path="$1"
  local -r source="$DOTFILES_BASE_PATH/$relative_path"
  local -r target="$HOME/$relative_path"

  if [ -z "$DOTFILES_BASE_PATH" ] || [ "$DOTFILES_BASE_PATH" -ef "$HOME" ]; then
    echo "Dotfile synchronization is off; $target stays as it is."
    return 0
  fi

  if [ ! -e "$source" ]; then
    echo >&2 "Warning: $source does not exist, so $target is not linked to it."
    return 0
  fi

  if [ -L "$target" ] && [ "$(readlink "$target")" == "$source" ]; then
    echo "$target already links to $source."
    return 0
  fi

  if [ -e "$target" ] || [ -L "$target" ]; then
    local -r backup="$target.macosbs-backup-$(date +%Y%m%d%H%M%S)"
    echo "Moving the existing $target to $backup..."
    mv "$target" "$backup"
  fi

  mkdir -p "$(dirname "$target")"
  ln -s "$source" "$target"
  echo "Linked $target to $source."
}
