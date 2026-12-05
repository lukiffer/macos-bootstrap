# Test fixture: a minimal .zshrc for the end-to-end run. It holds no secrets.
export ZSH="$HOME/.oh-my-zsh"
ZSH_THEME="powerlevel10k/powerlevel10k"
plugins=(git zsh-autosuggestions)
source "$ZSH/oh-my-zsh.sh"

[[ -f "$HOME/.p10k.zsh" ]] && source "$HOME/.p10k.zsh"

export MACOSBS_TEST_ZSHRC_LOADED=1
