#!/usr/bin/env bash

function describe_actions() {
  echo "   📦  Install the latest Oh My Zsh from source"
  echo "   🛠  Set appropriate permissions on the Homebrew zsh directories"
  echo "   🛠  Configure syncing of .zshrc (an existing .zshrc is moved aside)"
}

function install() {
  if [ -d "$HOME/.oh-my-zsh" ]; then
    echo "Oh My Zsh is already installed."
  else
    echo "Installing Oh My Zsh..."
    # Prevent the installer from starting a zsh subshell inside the installer. MACOSBS__ZSH_CHANGE_SHELL=false also
    # keeps it from changing the login shell, which asks for the user's password.
    local change_shell="yes"
    if [ "$MACOSBS__ZSH_CHANGE_SHELL" == "false" ]; then
      change_shell="no"
    fi
    RUNZSH="no" CHSH="$change_shell" sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
    echo "Oh My Zsh installed."
  fi

  # Restrict permissions for auto-completions, which zsh's compaudit rejects when they are group or world writable.
  local zsh_share_path
  for zsh_share_path in /opt/homebrew/share/zsh /usr/local/share/zsh; do
    if [ -d "$zsh_share_path" ] && [ -O "$zsh_share_path" ]; then
      echo "Updating permissions on $zsh_share_path..."
      chmod -R 755 "$zsh_share_path"
    fi
  done

  echo "Symlinking .zshrc to $DOTFILES_BASE_PATH..."
  link_dotfile ".zshrc"
  if [ -e "$DOTFILES_BASE_PATH/.zshrc" ]; then
    chmod 600 "$DOTFILES_BASE_PATH/.zshrc"
  fi
}
