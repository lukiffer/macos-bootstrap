#!/usr/bin/env bash
#
# Runs the whole bootstrap on THIS machine, from init.sh, with a test profile, then runs verify.sh. It installs and
# changes a lot, so it runs only in a throwaway machine: a Tart virtual machine (test/e2e/tart.sh) or a CI runner.
#
# Usage: test/e2e/run.sh --yes-this-machine [--repository <URL or path>] [--ref <ref>] [--artifacts <directory>]
#                        <profile env file>...
#
#   --yes-this-machine   Confirms that this machine may be changed.
#   --repository         What init.sh clones. Default: the repository that holds this script.
#   --ref                The ref that init.sh checks out. Default: the commit checked out in that repository.
#   --artifacts          Where the logs and the run's state go. Default: a new temporary directory.
#   <profile env file>   Env files that answer the bootstrap's prompts; later files win.

set -eo pipefail

SCRIPT_PATH="$(
  cd "$(dirname "${BASH_SOURCE[0]}")"
  pwd -P
)"
REPO_PATH="$(cd "$SCRIPT_PATH/../.." && pwd -P)"

CONFIRMED="false"
REPOSITORY="$REPO_PATH"
REF=""
ARTIFACTS_PATH=""
PROFILES=()

function log() {
  echo "[run.sh $(date +%H:%M:%S)] $*"
}

function parse_arguments() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --yes-this-machine) CONFIRMED="true" ;;
      --repository) REPOSITORY="$2"; shift ;;
      --ref) REF="$2"; shift ;;
      --artifacts) ARTIFACTS_PATH="$2"; shift ;;
      -*)
        echo >&2 "Unknown argument: $1"
        return 1
        ;;
      *) PROFILES+=("$1") ;;
    esac
    shift
  done

  if [ "$CONFIRMED" != "true" ]; then
    echo >&2 "This runs the whole bootstrap on this machine. Run it only in a throwaway machine, with --yes-this-machine."
    return 1
  fi
  if [ "${#PROFILES[@]}" -eq 0 ]; then
    echo >&2 "Name at least one profile env file, e.g. test/e2e/profile.env."
    return 1
  fi
  if [ -z "$REF" ]; then
    # Before the Command Line Tools are installed, git is not usable; HEAD is the branch the clone checks out.
    REF="$(git -C "$REPOSITORY" rev-parse HEAD 2>/dev/null || echo HEAD)"
  fi
  if [ -z "$ARTIFACTS_PATH" ]; then
    ARTIFACTS_PATH="$(mktemp -d)"
  fi
  mkdir -p "$ARTIFACTS_PATH"
}

# Copies the dotfile fixtures to a new temporary directory, which the dotfile modules link to.
function prepare_dotfiles() {
  DOTFILES_PATH="$(mktemp -d)/dotfiles"
  cp -R "$SCRIPT_PATH/fixtures/dotfiles" "$DOTFILES_PATH"
  # git does not keep the permissions that gpg and ssh want.
  chmod 700 "$DOTFILES_PATH/.gnupg" "$DOTFILES_PATH/.ssh"
  log "Dotfile fixtures are in $DOTFILES_PATH."
}

# Writes the env file that the bootstrap loads: the profiles, then the dotfiles path.
function write_env_file() {
  ENV_FILE="$ARTIFACTS_PATH/bootstrap.env"
  local profile
  : > "$ENV_FILE"
  for profile in "${PROFILES[@]}"; do
    {
      echo "# From $profile"
      cat "$profile"
      echo ""
    } >> "$ENV_FILE"
  done
  echo "MACOSBS__DOTFILES_BASE_PATH=\"$DOTFILES_PATH\"" >> "$ENV_FILE"
}

# Records what Homebrew has before the bootstrap (on a CI runner, which has Homebrew already), so that verify.sh can
# tell packages that the modules installed from packages that the environment brought.
function record_baseline() {
  local -r baseline_path="$ARTIFACTS_PATH/baseline"
  mkdir -p "$baseline_path"
  local brew_path
  for brew_path in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [ -x "$brew_path" ]; then
      "$brew_path" list --formula -1 > "$baseline_path/formulae.txt"
      "$brew_path" list --cask -1 > "$baseline_path/casks.txt"
      "$brew_path" tap > "$baseline_path/taps.txt"
      log "Homebrew is already installed; recorded its packages in $baseline_path."
      return
    fi
  done
  : > "$baseline_path/formulae.txt"
  : > "$baseline_path/casks.txt"
  : > "$baseline_path/taps.txt"
}

# Creates a placeholder app bundle for each built-in app that the macos-remove-builtin-apps module removes and that this
# machine does not have (a new Tart virtual machine and a CI runner have none of them), so that the module's removal is
# really checked.
function prepare_builtin_apps() {
  local app
  for app in GarageBand Keynote Numbers Pages iMovie; do
    if [ -e "/Applications/$app.app" ]; then
      continue
    fi
    sudo mkdir -p "/Applications/$app.app/Contents"
    sudo tee "/Applications/$app.app/Contents/Info.plist" > /dev/null <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key>
	<string>com.example.macosbs-placeholder.$app</string>
	<key>CFBundleName</key>
	<string>$app</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
</dict>
</plist>
PLIST
    log "Created the placeholder /Applications/$app.app for the module that removes it."
  done
}

function main() {
  parse_arguments "$@"
  prepare_dotfiles
  write_env_file
  record_baseline
  prepare_builtin_apps

  export MACOSBS__REPOSITORY_URL="$REPOSITORY"
  export MACOSBS__REPOSITORY_REF="$REF"
  export MACOSBS__REPOSITORY_PATH="${MACOSBS__REPOSITORY_PATH:-$HOME/.macos-bootstrap}"
  export MACOSBS__SKIP_UPDATES="true"
  export MACOSBS__ENV_FILE="$ENV_FILE"

  log "Running init.sh from $REPOSITORY ($REF). Output: $ARTIFACTS_PATH/bootstrap.log"
  local result=0
  # No input: a prompt that the profile does not answer reads end of input, so it cannot wait.
  # init.sh runs as the README says to run it: as the text of the script, not as a file.
  bash -c "$(cat "$REPO_PATH/init.sh")" < /dev/null 2>&1 | tee "$ARTIFACTS_PATH/bootstrap.log" || result=$?
  if [ "$result" -ne 0 ]; then
    log "The bootstrap FAILED with exit code $result. Running verify.sh anyway, to show what is in place."
  fi

  log "Running verify.sh. Output: $ARTIFACTS_PATH/verify.log"
  local verify_result=0
  bash "$SCRIPT_PATH/verify.sh" \
    --env-file "$ENV_FILE" \
    --state-path "$MACOSBS__REPOSITORY_PATH" \
    --baseline "$ARTIFACTS_PATH/baseline" \
    2>&1 | tee "$ARTIFACTS_PATH/verify.log" || verify_result=$?

  if [ "$result" -ne 0 ]; then
    return "$result"
  fi
  return "$verify_result"
}

main "$@"
